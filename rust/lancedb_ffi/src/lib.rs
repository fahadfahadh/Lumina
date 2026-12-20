use std::collections::HashMap;
use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::panic::{self, AssertUnwindSafe};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicI64, Ordering};
use std::sync::{Arc, Mutex, OnceLock};

use arrow_array::{
    Array, ArrayRef, BooleanArray, FixedSizeListArray, Float32Array, Int32Array, Int64Array,
    RecordBatch, RecordBatchIterator, StringArray,
};
use arrow_schema::{DataType, Field, Schema, SchemaRef};
use futures::TryStreamExt;
use lancedb::query::{ExecutableQuery, QueryBase, Select};
use lancedb::table::OptimizeAction;
use lancedb::{Connection, DistanceType, Table};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use tokio::runtime::{Builder as RuntimeBuilder, Runtime};

const EMBEDDING_DIM: i32 = 512;
const FACE_EMBEDDING_DIM: i32 = 128;
const CLIP_IMAGE_SIZE: u32 = 224;
const CLIP_PLANE_LEN: usize = (CLIP_IMAGE_SIZE * CLIP_IMAGE_SIZE) as usize;
const CLIP_TENSOR_LEN: usize = 3 * CLIP_PLANE_LEN;
const CLIP_MEAN: [f32; 3] = [0.48145466, 0.4578275, 0.40821073];
const CLIP_STD: [f32; 3] = [0.26862954, 0.26130258, 0.27577711];
const PHOTOS_TABLE: &str = "photos";
const FOLDERS_TABLE: &str = "smart_folders";
const INSIGHTS_TABLE: &str = "photo_insights";
const FACES_TABLE: &str = "faces";

struct DbContext {
    dir: PathBuf,
    conn: Connection,
}

static RUNTIME: OnceLock<Runtime> = OnceLock::new();
static HANDLES: OnceLock<Mutex<HashMap<i64, Arc<DbContext>>>> = OnceLock::new();
static NEXT_HANDLE: AtomicI64 = AtomicI64::new(1);

fn runtime() -> &'static Runtime {
    RUNTIME.get_or_init(|| {
        RuntimeBuilder::new_multi_thread()
            .worker_threads(2)
            .enable_all()
            .build()
            .expect("Failed to initialize Tokio runtime for LanceDB")
    })
}

fn handles() -> &'static Mutex<HashMap<i64, Arc<DbContext>>> {
    HANDLES.get_or_init(|| Mutex::new(HashMap::new()))
}

fn get_context(handle: i64) -> Result<Arc<DbContext>, String> {
    let map = handles().lock().map_err(|_| "Handle lock poisoned".to_string())?;
    map.get(&handle)
        .cloned()
        .ok_or_else(|| format!("Invalid LanceDB handle: {handle}"))
}

fn cstr_to_str(ptr: *const c_char) -> Result<String, String> {
    if ptr.is_null() {
        return Err("Null string pointer".to_string());
    }
    unsafe { CStr::from_ptr(ptr) }
        .to_str()
        .map(|s| s.to_string())
        .map_err(|e| format!("Invalid UTF-8 string: {e}"))
}

fn opt_cstr_to_str(ptr: *const c_char) -> Result<Option<String>, String> {
    if ptr.is_null() {
        return Ok(None);
    }
    let s = cstr_to_str(ptr)?;
    let trimmed = s.trim();
    if trimmed.is_empty() {
        Ok(None)
    } else {
        Ok(Some(trimmed.to_string()))
    }
}

fn into_c_json(value: Value) -> *mut c_char {
    let text = serde_json::to_string(&value)
        .unwrap_or_else(|e| format!(r#"{{"ok":false,"error":"Serialization error: {e}"}}"#));
    CString::new(text)
        .unwrap_or_else(|_| {
            CString::new(r#"{"ok":false,"error":"Interior NUL byte in JSON"}"#).unwrap()
        })
        .into_raw()
}

fn ok_json(data: Value) -> *mut c_char {
    into_c_json(json!({ "ok": true, "data": data }))
}

fn err_json(msg: impl ToString) -> *mut c_char {
    into_c_json(json!({ "ok": false, "error": msg.to_string() }))
}

fn ffi_guard<F>(f: F) -> *mut c_char
where
    F: FnOnce() -> Result<Value, String>,
{
    match panic::catch_unwind(AssertUnwindSafe(f)) {
        Ok(Ok(data)) => ok_json(data),
        Ok(Err(err)) => err_json(err),
        Err(payload) => {
            let msg = if let Some(s) = payload.downcast_ref::<&str>() {
                (*s).to_string()
            } else if let Some(s) = payload.downcast_ref::<String>() {
                s.clone()
            } else {
                "Unknown Rust panic".to_string()
            };
            err_json(format!("Rust panic: {msg}"))
        }
    }
}

fn escape_sql_str(s: &str) -> String {
    s.replace('\'', "''")
}

fn build_in_clause(col: &str, ids: &[String]) -> String {
    let quoted: Vec<String> = ids
        .iter()
        .map(|id| format!("'{}'", escape_sql_str(id)))
        .collect();
    format!("{col} IN ({})", quoted.join(", "))
}

fn photos_schema(dim: i32) -> SchemaRef {
    Arc::new(Schema::new(vec![
        Field::new("media_id", DataType::Utf8, false),
        Field::new("title", DataType::Utf8, false),
        Field::new("album_name", DataType::Utf8, false),
        Field::new("width", DataType::Int32, false),
        Field::new("height", DataType::Int32, false),
        Field::new("created_at", DataType::Int64, false),
        Field::new("modified_at", DataType::Int64, false),
        Field::new("smart_folder_id", DataType::Utf8, false),
        Field::new("smart_score", DataType::Float32, false),
        Field::new("is_manual_folder", DataType::Boolean, false),
        Field::new("is_favorite", DataType::Boolean, false),
        Field::new(
            "vector",
            DataType::FixedSizeList(Arc::new(Field::new("item", DataType::Float32, true)), dim),
            false,
        ),
    ]))
}

fn smart_folders_schema(dim: i32) -> SchemaRef {
    Arc::new(Schema::new(vec![
        Field::new("folder_id", DataType::Utf8, false),
        Field::new("name", DataType::Utf8, false),
        Field::new("prompt", DataType::Utf8, false),
        Field::new("icon_name", DataType::Utf8, false),
        Field::new("color_hex", DataType::Int64, false),
        Field::new("is_system", DataType::Boolean, false),
        Field::new("sort_order", DataType::Int32, false),
        Field::new(
            "vector",
            DataType::FixedSizeList(Arc::new(Field::new("item", DataType::Float32, true)), dim),
            false,
        ),
    ]))
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct PhotoMeta {
    media_id: String,
    title: String,
    album_name: String,
    width: i32,
    height: i32,
    created_at: i64,
    modified_at: i64,
    smart_folder_id: String,
    smart_score: f32,
    is_manual_folder: bool,
    is_favorite: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct SmartFolderMeta {
    folder_id: String,
    name: String,
    prompt: String,
    icon_name: String,
    color_hex: i64,
    is_system: bool,
    sort_order: i32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct PhotoInsightMeta {
    media_id: String,
    #[serde(default)]
    ocr_text: String,
    #[serde(default)]
    blur_score: f32,
    #[serde(default)]
    aesthetic_score: f32,
    #[serde(default)]
    dominant_color: i64,
    #[serde(default)]
    color_bucket: String,
    #[serde(default)]
    mood_tag: String,
    #[serde(default)]
    auto_tags_json: String,
    #[serde(default)]
    is_screenshot: bool,
    #[serde(default)]
    updated_at: i64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct FaceMeta {
    face_id: String,
    media_id: String,
    bbox_x: f32,
    bbox_y: f32,
    bbox_w: f32,
    bbox_h: f32,
    confidence: f32,
    #[serde(default)]
    cluster_id: String,
    #[serde(default)]
    person_name: String,
}

#[derive(Debug, Clone, Serialize)]
struct ImageVisualMetrics {
    blur_score: f32,
    dominant_color: i64,
    color_bucket: String,
    brightness: f32,
    contrast: f32,
}

fn insights_schema() -> SchemaRef {
    Arc::new(Schema::new(vec![
        Field::new("media_id", DataType::Utf8, false),
        Field::new("ocr_text", DataType::Utf8, false),
        Field::new("blur_score", DataType::Float32, false),
        Field::new("aesthetic_score", DataType::Float32, false),
        Field::new("dominant_color", DataType::Int64, false),
        Field::new("color_bucket", DataType::Utf8, false),
        Field::new("mood_tag", DataType::Utf8, false),
        Field::new("auto_tags_json", DataType::Utf8, false),
        Field::new("is_screenshot", DataType::Boolean, false),
        Field::new("updated_at", DataType::Int64, false),
    ]))
}

fn faces_schema(dim: i32) -> SchemaRef {
    Arc::new(Schema::new(vec![
        Field::new("face_id", DataType::Utf8, false),
        Field::new("media_id", DataType::Utf8, false),
        Field::new("bbox_x", DataType::Float32, false),
        Field::new("bbox_y", DataType::Float32, false),
        Field::new("bbox_w", DataType::Float32, false),
        Field::new("bbox_h", DataType::Float32, false),
        Field::new("confidence", DataType::Float32, false),
        Field::new("cluster_id", DataType::Utf8, false),
        Field::new("person_name", DataType::Utf8, false),
        Field::new(
            "vector",
            DataType::FixedSizeList(Arc::new(Field::new("item", DataType::Float32, true)), dim),
            false,
        ),
    ]))
}

fn build_insights_batch(metas: &[PhotoInsightMeta]) -> Result<RecordBatch, String> {
    let media_ids: Vec<&str> = metas.iter().map(|m| m.media_id.as_str()).collect();
    let ocrs: Vec<&str> = metas.iter().map(|m| m.ocr_text.as_str()).collect();
    let blurs: Vec<f32> = metas.iter().map(|m| m.blur_score).collect();
    let aesthetics: Vec<f32> = metas.iter().map(|m| m.aesthetic_score).collect();
    let colors: Vec<i64> = metas.iter().map(|m| m.dominant_color).collect();
    let buckets: Vec<&str> = metas.iter().map(|m| m.color_bucket.as_str()).collect();
    let moods: Vec<&str> = metas.iter().map(|m| m.mood_tag.as_str()).collect();
    let tags: Vec<&str> = metas.iter().map(|m| m.auto_tags_json.as_str()).collect();
    let screenshots: Vec<bool> = metas.iter().map(|m| m.is_screenshot).collect();
    let updated: Vec<i64> = metas.iter().map(|m| m.updated_at).collect();

    RecordBatch::try_new(
        insights_schema(),
        vec![
            Arc::new(StringArray::from(media_ids)),
            Arc::new(StringArray::from(ocrs)),
            Arc::new(Float32Array::from(blurs)),
            Arc::new(Float32Array::from(aesthetics)),
            Arc::new(Int64Array::from(colors)),
            Arc::new(StringArray::from(buckets)),
            Arc::new(StringArray::from(moods)),
            Arc::new(StringArray::from(tags)),
            Arc::new(BooleanArray::from(screenshots)),
            Arc::new(Int64Array::from(updated)),
        ],
    )
    .map_err(|e| format!("Failed creating photo_insights RecordBatch: {e}"))
}

fn build_faces_batch(
    metas: &[FaceMeta],
    flat_vectors: &[f32],
    dim: i32,
) -> Result<RecordBatch, String> {
    let count = metas.len();
    let expected = count * (dim as usize);
    if flat_vectors.len() != expected {
        return Err(format!(
            "Face vector length {} does not match count({count}) * dim({dim})",
            flat_vectors.len()
        ));
    }

    let face_ids: Vec<&str> = metas.iter().map(|m| m.face_id.as_str()).collect();
    let media_ids: Vec<&str> = metas.iter().map(|m| m.media_id.as_str()).collect();
    let bxs: Vec<f32> = metas.iter().map(|m| m.bbox_x).collect();
    let bys: Vec<f32> = metas.iter().map(|m| m.bbox_y).collect();
    let bws: Vec<f32> = metas.iter().map(|m| m.bbox_w).collect();
    let bhs: Vec<f32> = metas.iter().map(|m| m.bbox_h).collect();
    let confs: Vec<f32> = metas.iter().map(|m| m.confidence).collect();
    let cids: Vec<&str> = metas.iter().map(|m| m.cluster_id.as_str()).collect();
    let names: Vec<&str> = metas.iter().map(|m| m.person_name.as_str()).collect();

    let item_field = Arc::new(Field::new("item", DataType::Float32, true));
    let vec_values = Arc::new(Float32Array::from(flat_vectors.to_vec())) as ArrayRef;
    let vector_col = FixedSizeListArray::try_new(item_field, dim, vec_values, None)
        .map_err(|e| format!("Failed creating face FixedSizeListArray: {e}"))?;

    RecordBatch::try_new(
        faces_schema(dim),
        vec![
            Arc::new(StringArray::from(face_ids)),
            Arc::new(StringArray::from(media_ids)),
            Arc::new(Float32Array::from(bxs)),
            Arc::new(Float32Array::from(bys)),
            Arc::new(Float32Array::from(bws)),
            Arc::new(Float32Array::from(bhs)),
            Arc::new(Float32Array::from(confs)),
            Arc::new(StringArray::from(cids)),
            Arc::new(StringArray::from(names)),
            Arc::new(vector_col),
        ],
    )
    .map_err(|e| format!("Failed creating faces RecordBatch: {e}"))
}

struct DisjointSet {
    parent: Vec<usize>,
    rank: Vec<u8>,
}

impl DisjointSet {
    fn new(n: usize) -> Self {
        Self {
            parent: (0..n).collect(),
            rank: vec![0; n],
        }
    }

    fn find(&mut self, mut x: usize) -> usize {
        while self.parent[x] != x {
            self.parent[x] = self.parent[self.parent[x]];
            x = self.parent[x];
        }
        x
    }

    fn union(&mut self, a: usize, b: usize) {
        let ra = self.find(a);
        let rb = self.find(b);
        if ra == rb {
            return;
        }
        if self.rank[ra] < self.rank[rb] {
            self.parent[ra] = rb;
        } else if self.rank[ra] > self.rank[rb] {
            self.parent[rb] = ra;
        } else {
            self.parent[rb] = ra;
            self.rank[ra] = self.rank[ra].saturating_add(1);
        }
    }
}

#[inline]
fn dot_product(a: &[f32], b: &[f32]) -> f32 {
    let mut sum = 0.0f32;
    let len = a.len().min(b.len());
    for i in 0..len {
        sum += a[i] * b[i];
    }
    sum
}

fn build_photos_batch(
    metas: &[PhotoMeta],
    flat_vectors: &[f32],
    dim: i32,
) -> Result<RecordBatch, String> {
    let count = metas.len();
    let expected = count * (dim as usize);
    if flat_vectors.len() != expected {
        return Err(format!(
            "Vector buffer length {} does not match count({count}) * dim({dim})",
            flat_vectors.len()
        ));
    }

    let media_ids: Vec<&str> = metas.iter().map(|m| m.media_id.as_str()).collect();
    let titles: Vec<&str> = metas.iter().map(|m| m.title.as_str()).collect();
    let albums: Vec<&str> = metas.iter().map(|m| m.album_name.as_str()).collect();
    let widths: Vec<i32> = metas.iter().map(|m| m.width).collect();
    let heights: Vec<i32> = metas.iter().map(|m| m.height).collect();
    let created_ats: Vec<i64> = metas.iter().map(|m| m.created_at).collect();
    let modified_ats: Vec<i64> = metas.iter().map(|m| m.modified_at).collect();
    let folder_ids: Vec<&str> = metas.iter().map(|m| m.smart_folder_id.as_str()).collect();
    let smart_scores: Vec<f32> = metas.iter().map(|m| m.smart_score).collect();
    let is_manuals: Vec<bool> = metas.iter().map(|m| m.is_manual_folder).collect();
    let is_favs: Vec<bool> = metas.iter().map(|m| m.is_favorite).collect();

    let item_field = Arc::new(Field::new("item", DataType::Float32, true));
    let vec_values = Arc::new(Float32Array::from(flat_vectors.to_vec())) as ArrayRef;
    let vector_col = FixedSizeListArray::try_new(item_field, dim, vec_values, None)
        .map_err(|e| format!("Failed creating FixedSizeListArray: {e}"))?;

    let schema = photos_schema(dim);
    RecordBatch::try_new(
        schema,
        vec![
            Arc::new(StringArray::from(media_ids)),
            Arc::new(StringArray::from(titles)),
            Arc::new(StringArray::from(albums)),
            Arc::new(Int32Array::from(widths)),
            Arc::new(Int32Array::from(heights)),
            Arc::new(Int64Array::from(created_ats)),
            Arc::new(Int64Array::from(modified_ats)),
            Arc::new(StringArray::from(folder_ids)),
            Arc::new(Float32Array::from(smart_scores)),
            Arc::new(BooleanArray::from(is_manuals)),
            Arc::new(BooleanArray::from(is_favs)),
            Arc::new(vector_col),
        ],
    )
    .map_err(|e| format!("Failed creating photos RecordBatch: {e}"))
}

fn build_folders_batch(
    metas: &[SmartFolderMeta],
    flat_vectors: &[f32],
    dim: i32,
) -> Result<RecordBatch, String> {
    let count = metas.len();
    let expected = count * (dim as usize);
    if flat_vectors.len() != expected {
        return Err(format!(
            "Folder vector length {} does not match count({count}) * dim({dim})",
            flat_vectors.len()
        ));
    }

    let folder_ids: Vec<&str> = metas.iter().map(|m| m.folder_id.as_str()).collect();
    let names: Vec<&str> = metas.iter().map(|m| m.name.as_str()).collect();
    let prompts: Vec<&str> = metas.iter().map(|m| m.prompt.as_str()).collect();
    let icons: Vec<&str> = metas.iter().map(|m| m.icon_name.as_str()).collect();
    let colors: Vec<i64> = metas.iter().map(|m| m.color_hex).collect();
    let is_systems: Vec<bool> = metas.iter().map(|m| m.is_system).collect();
    let orders: Vec<i32> = metas.iter().map(|m| m.sort_order).collect();

    let item_field = Arc::new(Field::new("item", DataType::Float32, true));
    let vec_values = Arc::new(Float32Array::from(flat_vectors.to_vec())) as ArrayRef;
    let vector_col = FixedSizeListArray::try_new(item_field, dim, vec_values, None)
        .map_err(|e| format!("Failed creating folder FixedSizeListArray: {e}"))?;

    let schema = smart_folders_schema(dim);
    RecordBatch::try_new(
        schema,
        vec![
            Arc::new(StringArray::from(folder_ids)),
            Arc::new(StringArray::from(names)),
            Arc::new(StringArray::from(prompts)),
            Arc::new(StringArray::from(icons)),
            Arc::new(Int64Array::from(colors)),
            Arc::new(BooleanArray::from(is_systems)),
            Arc::new(Int32Array::from(orders)),
            Arc::new(vector_col),
        ],
    )
    .map_err(|e| format!("Failed creating smart_folders RecordBatch: {e}"))
}

async fn ensure_table(conn: &Connection, name: &str, schema: SchemaRef) -> Result<Table, String> {
    let names = conn
        .table_names()
        .execute()
        .await
        .map_err(|e| format!("Failed listing tables: {e}"))?;
    if names.iter().any(|n| n == name) {
        open_table_checked(conn, name).await
    } else {
        conn.create_empty_table(name, schema)
            .execute()
            .await
            .map_err(|e| format!("Failed creating table '{name}': {e}"))
    }
}

async fn open_table_checked(conn: &Connection, name: &str) -> Result<Table, String> {
    conn.open_table(name)
        .execute()
        .await
        .map_err(|e| format!("Failed opening table '{name}': {e}"))
}

fn dir_size_bytes(path: &Path) -> u64 {
    let mut total = 0u64;
    if let Ok(entries) = std::fs::read_dir(path) {
        for entry in entries.flatten() {
            let p = entry.path();
            if p.is_dir() {
                total = total.saturating_add(dir_size_bytes(&p));
            } else if let Ok(meta) = entry.metadata() {
                total = total.saturating_add(meta.len());
            }
        }
    }
    total
}

fn cosine_similarity(a: &[f32], b: &[f32]) -> f32 {
    let mut dot = 0.0f32;
    let mut norm_a = 0.0f32;
    let mut norm_b = 0.0f32;
    for (&x, &y) in a.iter().zip(b.iter()) {
        dot += x * y;
        norm_a += x * x;
        norm_b += y * y;
    }
    let denom = (norm_a.sqrt() * norm_b.sqrt()).max(1e-12);
    (dot / denom).clamp(-1.0, 1.0)
}

fn col_str<'a>(batch: &'a RecordBatch, name: &str) -> Result<&'a StringArray, String> {
    batch
        .column_by_name(name)
        .ok_or_else(|| format!("Missing column '{name}'"))?
        .as_any()
        .downcast_ref::<StringArray>()
        .ok_or_else(|| format!("Column '{name}' is not StringArray"))
}

fn col_i32<'a>(batch: &'a RecordBatch, name: &str) -> Result<&'a Int32Array, String> {
    batch
        .column_by_name(name)
        .ok_or_else(|| format!("Missing column '{name}'"))?
        .as_any()
        .downcast_ref::<Int32Array>()
        .ok_or_else(|| format!("Column '{name}' is not Int32Array"))
}

fn col_i64<'a>(batch: &'a RecordBatch, name: &str) -> Result<&'a Int64Array, String> {
    batch
        .column_by_name(name)
        .ok_or_else(|| format!("Missing column '{name}'"))?
        .as_any()
        .downcast_ref::<Int64Array>()
        .ok_or_else(|| format!("Column '{name}' is not Int64Array"))
}

fn col_f32<'a>(batch: &'a RecordBatch, name: &str) -> Result<&'a Float32Array, String> {
    batch
        .column_by_name(name)
        .ok_or_else(|| format!("Missing column '{name}'"))?
        .as_any()
        .downcast_ref::<Float32Array>()
        .ok_or_else(|| format!("Column '{name}' is not Float32Array"))
}

fn col_bool<'a>(batch: &'a RecordBatch, name: &str) -> Result<&'a BooleanArray, String> {
    batch
        .column_by_name(name)
        .ok_or_else(|| format!("Missing column '{name}'"))?
        .as_any()
        .downcast_ref::<BooleanArray>()
        .ok_or_else(|| format!("Column '{name}' is not BooleanArray"))
}

fn col_fsl<'a>(batch: &'a RecordBatch, name: &str) -> Result<&'a FixedSizeListArray, String> {
    batch
        .column_by_name(name)
        .ok_or_else(|| format!("Missing column '{name}'"))?
        .as_any()
        .downcast_ref::<FixedSizeListArray>()
        .ok_or_else(|| format!("Column '{name}' is not FixedSizeListArray"))
}

async fn execute_vector_search(
    table: &Table,
    query_vec: Vec<f32>,
    limit: usize,
    filter_sql: Option<String>,
) -> Result<Value, String> {
    let mut vq = table
        .vector_search(query_vec)
        .map_err(|e| format!("Failed creating vector search: {e}"))?
        .column("vector")
        .distance_type(DistanceType::Cosine)
        .limit(limit);

    if let Some(filter) = filter_sql {
        vq = vq.only_if(filter);
    }

    let vq = vq.select(Select::columns(&[
        "media_id",
        "title",
        "album_name",
        "smart_folder_id",
        "smart_score",
        "is_favorite",
        "_distance",
    ]));

    let stream = vq
        .execute()
        .await
        .map_err(|e| format!("Failed executing vector search: {e}"))?;
    let batches: Vec<RecordBatch> = stream
        .try_collect()
        .await
        .map_err(|e| format!("Failed collecting vector search stream: {e}"))?;

    let mut hits = Vec::new();
    for batch in batches {
        let media_ids = col_str(&batch, "media_id")?;
        let titles = col_str(&batch, "title")?;
        let albums = col_str(&batch, "album_name")?;
        let folder_ids = col_str(&batch, "smart_folder_id")?;
        let smart_scores = col_f32(&batch, "smart_score")?;
        let is_favs = col_bool(&batch, "is_favorite")?;
        let distances = col_f32(&batch, "_distance")?;

        for row in 0..batch.num_rows() {
            let distance = distances.value(row);
            let similarity = (1.0 - distance).clamp(-1.0, 1.0);
            hits.push(json!({
                "media_id": media_ids.value(row),
                "title": titles.value(row),
                "album_name": albums.value(row),
                "smart_folder_id": folder_ids.value(row),
                "smart_score": smart_scores.value(row),
                "is_favorite": is_favs.value(row),
                "distance": distance,
                "similarity": similarity,
            }));
        }
    }

    Ok(Value::Array(hits))
}

#[unsafe(no_mangle)]
pub extern "C" fn lancedb_open(db_dir: *const c_char) -> *mut c_char {
    ffi_guard(|| {
        let path_str = cstr_to_str(db_dir)?;
        let dir = PathBuf::from(&path_str);
        std::fs::create_dir_all(&dir)
            .map_err(|e| format!("Failed creating LanceDB dir '{path_str}': {e}"))?;

        let conn = runtime().block_on(async {
            let conn = lancedb::connect(&path_str)
                .execute()
                .await
                .map_err(|e| format!("Failed connecting to LanceDB at '{path_str}': {e}"))?;
            ensure_table(&conn, PHOTOS_TABLE, photos_schema(EMBEDDING_DIM)).await?;
            ensure_table(&conn, FOLDERS_TABLE, smart_folders_schema(EMBEDDING_DIM)).await?;
            ensure_table(&conn, INSIGHTS_TABLE, insights_schema()).await?;
            ensure_table(&conn, FACES_TABLE, faces_schema(FACE_EMBEDDING_DIM)).await?;
            Ok::<Connection, String>(conn)
        })?;

        let handle = NEXT_HANDLE.fetch_add(1, Ordering::Relaxed);
        let ctx = Arc::new(DbContext { dir, conn });
        handles()
            .lock()
            .map_err(|_| "Handle lock poisoned".to_string())?
            .insert(handle, ctx);

        Ok(json!({ "handle": handle }))
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn lancedb_close(handle: i64) -> *mut c_char {
    ffi_guard(|| {
        let removed = handles()
            .lock()
            .map_err(|_| "Handle lock poisoned".to_string())?
            .remove(&handle)
            .is_some();
        Ok(json!({ "closed": removed }))
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn lancedb_upsert_photos(
    handle: i64,
    meta_json: *const c_char,
    vectors_ptr: *const f32,
    count: i32,
    dim: i32,
) -> *mut c_char {
    ffi_guard(|| {
        let ctx = get_context(handle)?;
        if count <= 0 {
            return Ok(json!({ "upserted": 0 }));
        }
        if dim != EMBEDDING_DIM {
            return Err(format!("Expected embedding dim {EMBEDDING_DIM}, got {dim}"));
        }
        if vectors_ptr.is_null() {
            return Err("Null vectors pointer".to_string());
        }

        let json_str = cstr_to_str(meta_json)?;
        let metas: Vec<PhotoMeta> = serde_json::from_str(&json_str)
            .map_err(|e| format!("Invalid photos metadata JSON: {e}"))?;
        if metas.len() != count as usize {
            return Err(format!(
                "Metadata count ({}) does not match count ({count})",
                metas.len()
            ));
        }

        let total_floats = (count as usize) * (dim as usize);
        let flat_vectors = unsafe { std::slice::from_raw_parts(vectors_ptr, total_floats) };
        let batch = build_photos_batch(&metas, flat_vectors, dim)?;
        let schema = batch.schema();

        runtime().block_on(async {
            let table = open_table_checked(&ctx.conn, PHOTOS_TABLE).await?;
            let reader = Box::new(RecordBatchIterator::new(vec![Ok(batch)], schema));
            let mut merge = table.merge_insert(&["media_id"]);
            merge
                .when_matched_update_all(None)
                .when_not_matched_insert_all();
            merge
                .execute(reader)
                .await
                .map_err(|e| format!("Failed upserting photos into LanceDB: {e}"))?;
            Ok::<(), String>(())
        })?;

        Ok(json!({ "upserted": count }))
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn lancedb_get_index_snapshot(handle: i64) -> *mut c_char {
    ffi_guard(|| {
        let ctx = get_context(handle)?;
        let snapshot = runtime().block_on(async {
            let table = open_table_checked(&ctx.conn, PHOTOS_TABLE).await?;
            let stream = table
                .query()
                .select(Select::columns(&[
                    "media_id",
                    "modified_at",
                    "smart_folder_id",
                    "smart_score",
                    "is_manual_folder",
                    "is_favorite",
                ]))
                .execute()
                .await
                .map_err(|e| format!("Failed querying index snapshot: {e}"))?;

            let batches: Vec<RecordBatch> = stream
                .try_collect()
                .await
                .map_err(|e| format!("Failed collecting snapshot batches: {e}"))?;

            let mut rows = Vec::new();
            for batch in batches {
                let media_ids = col_str(&batch, "media_id")?;
                let modified_ats = col_i64(&batch, "modified_at")?;
                let folder_ids = col_str(&batch, "smart_folder_id")?;
                let smart_scores = col_f32(&batch, "smart_score")?;
                let is_manuals = col_bool(&batch, "is_manual_folder")?;
                let is_favs = col_bool(&batch, "is_favorite")?;

                for row in 0..batch.num_rows() {
                    rows.push(json!({
                        "media_id": media_ids.value(row),
                        "modified_at": modified_ats.value(row),
                        "smart_folder_id": folder_ids.value(row),
                        "smart_score": smart_scores.value(row),
                        "is_manual_folder": is_manuals.value(row),
                        "is_favorite": is_favs.value(row),
                    }));
                }
            }
            Ok::<Vec<Value>, String>(rows)
        })?;

        let storage_bytes = dir_size_bytes(&ctx.dir);
        Ok(json!({
            "photos": snapshot,
            "storage_bytes": storage_bytes,
        }))
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn lancedb_vector_search(
    handle: i64,
    query_ptr: *const f32,
    dim: i32,
    limit: i32,
    filter_sql: *const c_char,
) -> *mut c_char {
    ffi_guard(|| {
        let ctx = get_context(handle)?;
        if dim != EMBEDDING_DIM {
            return Err(format!("Expected query dim {EMBEDDING_DIM}, got {dim}"));
        }
        if query_ptr.is_null() {
            return Err("Null query vector pointer".to_string());
        }
        let limit = limit.max(1) as usize;
        let filter = opt_cstr_to_str(filter_sql)?;
        let query_vec = unsafe { std::slice::from_raw_parts(query_ptr, dim as usize) }.to_vec();

        runtime().block_on(async {
            let table = open_table_checked(&ctx.conn, PHOTOS_TABLE).await?;
            let count = table
                .count_rows(None)
                .await
                .map_err(|e| format!("Failed counting photos rows: {e}"))?;
            if count == 0 {
                return Ok(Value::Array(Vec::new()));
            }
            execute_vector_search(&table, query_vec, limit, filter).await
        })
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn lancedb_find_similar_to_media(
    handle: i64,
    media_id: *const c_char,
    limit: i32,
) -> *mut c_char {
    ffi_guard(|| {
        let ctx = get_context(handle)?;
        let id = cstr_to_str(media_id)?;
        let limit = limit.max(1) as usize;
        let escaped_id = escape_sql_str(&id);

        runtime().block_on(async {
            let table = open_table_checked(&ctx.conn, PHOTOS_TABLE).await?;
            let stream = table
                .query()
                .only_if(format!("media_id = '{escaped_id}'"))
                .select(Select::columns(&["vector"]))
                .limit(1)
                .execute()
                .await
                .map_err(|e| format!("Failed fetching source vector: {e}"))?;

            let batches: Vec<RecordBatch> = stream
                .try_collect()
                .await
                .map_err(|e| format!("Failed reading source vector stream: {e}"))?;

            let mut source_vec: Option<Vec<f32>> = None;
            if let Some(batch) = batches.first()
                && batch.num_rows() > 0
            {
                let fsl = col_fsl(batch, "vector")?;
                let values = fsl
                    .values()
                    .as_any()
                    .downcast_ref::<Float32Array>()
                    .ok_or_else(|| "Vector values are not Float32Array".to_string())?;
                let dim = fsl.value_length() as usize;
                if values.len() >= dim {
                    source_vec = Some(values.values()[0..dim].to_vec());
                }
            }

            let Some(vec) = source_vec else {
                return Ok(Value::Array(Vec::new()));
            };

            let filter = Some(format!("media_id != '{escaped_id}'"));
            execute_vector_search(&table, vec, limit, filter).await
        })
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn lancedb_upsert_smart_folders(
    handle: i64,
    folders_json: *const c_char,
    vectors_ptr: *const f32,
    count: i32,
    dim: i32,
) -> *mut c_char {
    ffi_guard(|| {
        let ctx = get_context(handle)?;
        if count <= 0 {
            return Ok(json!({ "upserted": 0 }));
        }
        if dim != EMBEDDING_DIM {
            return Err(format!("Expected folder dim {EMBEDDING_DIM}, got {dim}"));
        }
        if vectors_ptr.is_null() {
            return Err("Null folder vectors pointer".to_string());
        }

        let json_str = cstr_to_str(folders_json)?;
        let metas: Vec<SmartFolderMeta> = serde_json::from_str(&json_str)
            .map_err(|e| format!("Invalid smart folders JSON: {e}"))?;
        if metas.len() != count as usize {
            return Err(format!(
                "Folder metadata count ({}) does not match count ({count})",
                metas.len()
            ));
        }

        let total_floats = (count as usize) * (dim as usize);
        let flat_vectors = unsafe { std::slice::from_raw_parts(vectors_ptr, total_floats) };
        let batch = build_folders_batch(&metas, flat_vectors, dim)?;
        let schema = batch.schema();

        runtime().block_on(async {
            let table = open_table_checked(&ctx.conn, FOLDERS_TABLE).await?;
            let reader = Box::new(RecordBatchIterator::new(vec![Ok(batch)], schema));
            let mut merge = table.merge_insert(&["folder_id"]);
            merge
                .when_matched_update_all(None)
                .when_not_matched_insert_all();
            merge
                .execute(reader)
                .await
                .map_err(|e| format!("Failed upserting smart_folders: {e}"))?;
            Ok::<(), String>(())
        })?;

        Ok(json!({ "upserted": count }))
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn lancedb_list_smart_folders(handle: i64) -> *mut c_char {
    ffi_guard(|| {
        let ctx = get_context(handle)?;
        let mut folders = runtime().block_on(async {
            let table = open_table_checked(&ctx.conn, FOLDERS_TABLE).await?;
            let stream = table
                .query()
                .execute()
                .await
                .map_err(|e| format!("Failed querying smart_folders: {e}"))?;
            let batches: Vec<RecordBatch> = stream
                .try_collect()
                .await
                .map_err(|e| format!("Failed collecting smart_folders: {e}"))?;

            let mut out: Vec<(i32, Value)> = Vec::new();
            for batch in batches {
                let ids = col_str(&batch, "folder_id")?;
                let names = col_str(&batch, "name")?;
                let prompts = col_str(&batch, "prompt")?;
                let icons = col_str(&batch, "icon_name")?;
                let colors = col_i64(&batch, "color_hex")?;
                let is_systems = col_bool(&batch, "is_system")?;
                let orders = col_i32(&batch, "sort_order")?;
                let fsl = col_fsl(&batch, "vector")?;
                let values = fsl
                    .values()
                    .as_any()
                    .downcast_ref::<Float32Array>()
                    .ok_or_else(|| "Folder vector values are not Float32Array".to_string())?;
                let dim = fsl.value_length() as usize;

                for row in 0..batch.num_rows() {
                    let start = row * dim;
                    let vec_slice = &values.values()[start..start + dim];
                    let order = orders.value(row);
                    out.push((
                        order,
                        json!({
                            "folder_id": ids.value(row),
                            "name": names.value(row),
                            "prompt": prompts.value(row),
                            "icon_name": icons.value(row),
                            "color_hex": colors.value(row),
                            "is_system": is_systems.value(row),
                            "sort_order": order,
                            "vector": vec_slice,
                        }),
                    ));
                }
            }
            out.sort_by_key(|(order, _)| *order);
            Ok::<Vec<Value>, String>(out.into_iter().map(|(_, v)| v).collect())
        })?;

        Ok(Value::Array(std::mem::take(&mut folders)))
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn lancedb_delete_smart_folder(
    handle: i64,
    folder_id: *const c_char,
    fallback_folder_id: *const c_char,
) -> *mut c_char {
    ffi_guard(|| {
        let ctx = get_context(handle)?;
        let fid = cstr_to_str(folder_id)?;
        let fallback = opt_cstr_to_str(fallback_folder_id)?;
        let esc_fid = escape_sql_str(&fid);

        runtime().block_on(async {
            let folders_table = open_table_checked(&ctx.conn, FOLDERS_TABLE).await?;
            folders_table
                .delete(&format!("folder_id = '{esc_fid}'"))
                .await
                .map_err(|e| format!("Failed deleting smart folder '{fid}': {e}"))?;

            if let Some(fb) = fallback {
                let photos_table = open_table_checked(&ctx.conn, PHOTOS_TABLE).await?;
                let esc_fb = escape_sql_str(&fb);
                photos_table
                    .update()
                    .only_if(format!("smart_folder_id = '{esc_fid}'"))
                    .column("smart_folder_id", format!("'{esc_fb}'"))
                    .column("is_manual_folder", "false")
                    .execute()
                    .await
                    .map_err(|e| format!("Failed reassigning photos from '{fid}': {e}"))?;
            }
            Ok::<(), String>(())
        })?;

        Ok(json!({ "deleted": fid }))
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn lancedb_reclassify_all_photos(handle: i64) -> *mut c_char {
    ffi_guard(|| {
        let ctx = get_context(handle)?;
        runtime().block_on(async {
            let folders_table = open_table_checked(&ctx.conn, FOLDERS_TABLE).await?;
            let f_stream = folders_table
                .query()
                .select(Select::columns(&["folder_id", "vector"]))
                .execute()
                .await
                .map_err(|e| format!("Failed loading smart folders: {e}"))?;
            let f_batches: Vec<RecordBatch> = f_stream
                .try_collect()
                .await
                .map_err(|e| format!("Failed collecting smart folders: {e}"))?;

            let mut folder_vecs: Vec<(String, Vec<f32>)> = Vec::new();
            for batch in f_batches {
                let ids = col_str(&batch, "folder_id")?;
                let fsl = col_fsl(&batch, "vector")?;
                let values = fsl
                    .values()
                    .as_any()
                    .downcast_ref::<Float32Array>()
                    .ok_or_else(|| "Folder vector column invalid".to_string())?;
                let dim = fsl.value_length() as usize;
                for row in 0..batch.num_rows() {
                    let start = row * dim;
                    folder_vecs.push((
                        ids.value(row).to_string(),
                        values.values()[start..start + dim].to_vec(),
                    ));
                }
            }

            if folder_vecs.is_empty() {
                return Ok(json!({ "reclassified": 0, "total_non_manual": 0 }));
            }

            let photos_table = open_table_checked(&ctx.conn, PHOTOS_TABLE).await?;
            let p_stream = photos_table
                .query()
                .only_if("is_manual_folder = false")
                .execute()
                .await
                .map_err(|e| format!("Failed querying non-manual photos: {e}"))?;
            let p_batches: Vec<RecordBatch> = p_stream
                .try_collect()
                .await
                .map_err(|e| format!("Failed collecting non-manual photos: {e}"))?;

            let mut updated_metas: Vec<PhotoMeta> = Vec::new();
            let mut updated_vecs: Vec<f32> = Vec::new();
            let mut total_non_manual: usize = 0;

            for batch in p_batches {
                let media_ids = col_str(&batch, "media_id")?;
                let titles = col_str(&batch, "title")?;
                let albums = col_str(&batch, "album_name")?;
                let widths = col_i32(&batch, "width")?;
                let heights = col_i32(&batch, "height")?;
                let created_ats = col_i64(&batch, "created_at")?;
                let modified_ats = col_i64(&batch, "modified_at")?;
                let cur_folders = col_str(&batch, "smart_folder_id")?;
                let cur_scores = col_f32(&batch, "smart_score")?;
                let is_manuals = col_bool(&batch, "is_manual_folder")?;
                let is_favs = col_bool(&batch, "is_favorite")?;
                let fsl = col_fsl(&batch, "vector")?;
                let values = fsl
                    .values()
                    .as_any()
                    .downcast_ref::<Float32Array>()
                    .ok_or_else(|| "Photo vector column invalid".to_string())?;
                let dim = fsl.value_length() as usize;

                for row in 0..batch.num_rows() {
                    total_non_manual += 1;
                    let start = row * dim;
                    let p_vec = &values.values()[start..start + dim];

                    let mut best_folder = cur_folders.value(row);
                    let mut best_score = f32::NEG_INFINITY;
                    for (fid, f_vec) in &folder_vecs {
                        let sim = cosine_similarity(p_vec, f_vec);
                        if sim > best_score {
                            best_score = sim;
                            best_folder = fid.as_str();
                        }
                    }

                    let prev_folder = cur_folders.value(row);
                    let prev_score = cur_scores.value(row);
                    if best_folder != prev_folder || (best_score - prev_score).abs() > 1e-4 {
                        updated_metas.push(PhotoMeta {
                            media_id: media_ids.value(row).to_string(),
                            title: titles.value(row).to_string(),
                            album_name: albums.value(row).to_string(),
                            width: widths.value(row),
                            height: heights.value(row),
                            created_at: created_ats.value(row),
                            modified_at: modified_ats.value(row),
                            smart_folder_id: best_folder.to_string(),
                            smart_score: best_score,
                            is_manual_folder: is_manuals.value(row),
                            is_favorite: is_favs.value(row),
                        });
                        updated_vecs.extend_from_slice(p_vec);
                    }
                }
            }

            let reclassified = updated_metas.len();
            if reclassified > 0 {
                for (meta_chunk, vec_chunk) in updated_metas
                    .chunks(256)
                    .zip(updated_vecs.chunks(256 * EMBEDDING_DIM as usize))
                {
                    let batch = build_photos_batch(meta_chunk, vec_chunk, EMBEDDING_DIM)?;
                    let schema = batch.schema();
                    let reader = Box::new(RecordBatchIterator::new(vec![Ok(batch)], schema));
                    let mut merge = photos_table.merge_insert(&["media_id"]);
                    merge
                        .when_matched_update_all(None)
                        .when_not_matched_insert_all();
                    merge
                        .execute(reader)
                        .await
                        .map_err(|e| format!("Failed writing reclassified batch: {e}"))?;
                }
            }

            Ok(json!({
                "reclassified": reclassified,
                "total_non_manual": total_non_manual,
            }))
        })
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn lancedb_set_photo_folder(
    handle: i64,
    media_ids_json: *const c_char,
    folder_id: *const c_char,
    is_manual: i32,
) -> *mut c_char {
    ffi_guard(|| {
        let ctx = get_context(handle)?;
        let ids_str = cstr_to_str(media_ids_json)?;
        let ids: Vec<String> =
            serde_json::from_str(&ids_str).map_err(|e| format!("Invalid media_ids JSON: {e}"))?;
        if ids.is_empty() {
            return Ok(json!({ "updated": 0 }));
        }
        let fid = cstr_to_str(folder_id)?;
        let esc_fid = escape_sql_str(&fid);
        let manual_sql = if is_manual != 0 { "true" } else { "false" };

        runtime().block_on(async {
            let table = open_table_checked(&ctx.conn, PHOTOS_TABLE).await?;
            for chunk in ids.chunks(200) {
                let predicate = build_in_clause("media_id", chunk);
                table
                    .update()
                    .only_if(predicate)
                    .column("smart_folder_id", format!("'{esc_fid}'"))
                    .column("is_manual_folder", manual_sql)
                    .execute()
                    .await
                    .map_err(|e| format!("Failed updating photo folder: {e}"))?;
            }
            Ok::<(), String>(())
        })?;

        Ok(json!({ "updated": ids.len() }))
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn lancedb_set_favorite(
    handle: i64,
    media_id: *const c_char,
    is_favorite: i32,
) -> *mut c_char {
    ffi_guard(|| {
        let ctx = get_context(handle)?;
        let id = cstr_to_str(media_id)?;
        let esc_id = escape_sql_str(&id);
        let fav_sql = if is_favorite != 0 { "true" } else { "false" };

        runtime().block_on(async {
            let table = open_table_checked(&ctx.conn, PHOTOS_TABLE).await?;
            table
                .update()
                .only_if(format!("media_id = '{esc_id}'"))
                .column("is_favorite", fav_sql)
                .execute()
                .await
                .map_err(|e| format!("Failed updating favorite flag: {e}"))?;
            Ok::<(), String>(())
        })?;

        Ok(json!({ "media_id": id, "is_favorite": is_favorite != 0 }))
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn lancedb_delete_photos(
    handle: i64,
    media_ids_json: *const c_char,
) -> *mut c_char {
    ffi_guard(|| {
        let ctx = get_context(handle)?;
        let ids_str = cstr_to_str(media_ids_json)?;
        let ids: Vec<String> =
            serde_json::from_str(&ids_str).map_err(|e| format!("Invalid media_ids JSON: {e}"))?;
        if ids.is_empty() {
            return Ok(json!({ "deleted": 0 }));
        }

        runtime().block_on(async {
            let photos_tbl = open_table_checked(&ctx.conn, PHOTOS_TABLE).await?;
            let insights_tbl = ensure_table(&ctx.conn, INSIGHTS_TABLE, insights_schema()).await?;
            let faces_tbl =
                ensure_table(&ctx.conn, FACES_TABLE, faces_schema(FACE_EMBEDDING_DIM)).await?;
            for chunk in ids.chunks(200) {
                let predicate = build_in_clause("media_id", chunk);
                photos_tbl
                    .delete(&predicate)
                    .await
                    .map_err(|e| format!("Failed deleting photos from LanceDB: {e}"))?;
                let _ = insights_tbl.delete(&predicate).await;
                let _ = faces_tbl.delete(&predicate).await;
            }
            Ok::<(), String>(())
        })?;

        Ok(json!({ "deleted": ids.len() }))
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn lancedb_compact(handle: i64) -> *mut c_char {
    ffi_guard(|| {
        let ctx = get_context(handle)?;
        runtime().block_on(async {
            for name in [PHOTOS_TABLE, FOLDERS_TABLE, INSIGHTS_TABLE, FACES_TABLE] {
                if let Ok(table) = open_table_checked(&ctx.conn, name).await {
                    let _ = table.optimize(OptimizeAction::All).await;
                }
            }
            Ok::<(), String>(())
        })?;

        let storage_bytes = dir_size_bytes(&ctx.dir);
        Ok(json!({ "storage_bytes": storage_bytes }))
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn lancedb_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe {
            let _ = CString::from_raw(ptr);
        }
    }
}

fn compute_visual_metrics(cropped: &image::RgbImage) -> ImageVisualMetrics {
    let w = cropped.width() as usize;
    let h = cropped.height() as usize;
    let total_px = (w * h) as f64;
    if w < 3 || h < 3 || total_px <= 0.0 {
        return ImageVisualMetrics {
            blur_score: 0.5,
            dominant_color: 0xFF888888,
            color_bucket: "Neutral".to_string(),
            brightness: 0.5,
            contrast: 0.2,
        };
    }

    let mut luma = Vec::with_capacity(w * h);
    let mut sum_l = 0.0f64;
    let mut sum_l2 = 0.0f64;
    let mut sum_r = 0.0f64;
    let mut sum_g = 0.0f64;
    let mut sum_b = 0.0f64;
    let mut sat_sum = 0.0f64;
    let mut warm_votes = 0u32;
    let mut cool_votes = 0u32;
    let mut hue_bins = [0u32; 12];
    let mut bin_rgb = [[0u64; 3]; 12];

    for px in cropped.pixels() {
        let r = px[0] as f64 / 255.0;
        let g = px[1] as f64 / 255.0;
        let b = px[2] as f64 / 255.0;
        let l = 0.299 * r + 0.587 * g + 0.114 * b;
        luma.push(l as f32);
        sum_l += l;
        sum_l2 += l * l;
        sum_r += r;
        sum_g += g;
        sum_b += b;

        let max_c = r.max(g).max(b);
        let min_c = r.min(g).min(b);
        let delta = max_c - min_c;
        let sat = if max_c > 1e-6 { delta / max_c } else { 0.0 };
        sat_sum += sat;

        if sat > 0.22 && max_c > 0.14 {
            let mut hue = if delta < 1e-6 {
                0.0
            } else if (max_c - r).abs() < 1e-6 {
                60.0 * (((g - b) / delta) % 6.0)
            } else if (max_c - g).abs() < 1e-6 {
                60.0 * (((b - r) / delta) + 2.0)
            } else {
                60.0 * (((r - g) / delta) + 4.0)
            };
            if hue < 0.0 {
                hue += 360.0;
            }
            let bin = ((hue / 30.0) as usize).min(11);
            hue_bins[bin] += 1;
            bin_rgb[bin][0] += px[0] as u64;
            bin_rgb[bin][1] += px[1] as u64;
            bin_rgb[bin][2] += px[2] as u64;

            if !(80.0..=270.0).contains(&hue) {
                warm_votes += 1;
            } else {
                cool_votes += 1;
            }
        }
    }

    let mean_l = sum_l / total_px;
    let var_l = (sum_l2 / total_px - mean_l * mean_l).max(0.0);
    let contrast = var_l.sqrt() as f32;
    let avg_sat = (sat_sum / total_px) as f32;

    // 4-neighbor Laplacian variance normalized to [0, 1] sharpness score
    let mut lap_sum = 0.0f64;
    let mut lap_sq = 0.0f64;
    let mut lap_n = 0.0f64;
    for y in 1..(h - 1) {
        let row = y * w;
        for x in 1..(w - 1) {
            let c = luma[row + x] as f64;
            let lap = luma[row + x - 1] as f64
                + luma[row + x + 1] as f64
                + luma[row - w + x] as f64
                + luma[row + w + x] as f64
                - 4.0 * c;
            lap_sum += lap;
            lap_sq += lap * lap;
            lap_n += 1.0;
        }
    }
    let lap_mean = if lap_n > 0.0 { lap_sum / lap_n } else { 0.0 };
    let lap_var = if lap_n > 0.0 {
        (lap_sq / lap_n - lap_mean * lap_mean).max(0.0)
    } else {
        0.0
    };
    // Empirically maps crisp images (~0.015+ variance on [0,1] luma) close to 0.7..1.0
    let blur_score = (1.0 - (-lap_var * 90.0).exp()).clamp(0.0, 1.0) as f32;

    let (dom_r, dom_g, dom_b) = if let Some((best_bin, &votes)) =
        hue_bins.iter().enumerate().max_by_key(|&(_, &v)| v)
    {
        if votes > 250 {
            let v = votes as u64;
            (
                (bin_rgb[best_bin][0] / v) as u8,
                (bin_rgb[best_bin][1] / v) as u8,
                (bin_rgb[best_bin][2] / v) as u8,
            )
        } else {
            (
                ((sum_r / total_px) * 255.0) as u8,
                ((sum_g / total_px) * 255.0) as u8,
                ((sum_b / total_px) * 255.0) as u8,
            )
        }
    } else {
        (
            ((sum_r / total_px) * 255.0) as u8,
            ((sum_g / total_px) * 255.0) as u8,
            ((sum_b / total_px) * 255.0) as u8,
        )
    };

    let dominant_color =
        0xFF00_0000i64 | ((dom_r as i64) << 16) | ((dom_g as i64) << 8) | (dom_b as i64);

    let color_bucket = if mean_l < 0.24 {
        "Dark"
    } else if mean_l > 0.78 && avg_sat < 0.24 {
        "Light"
    } else if avg_sat > 0.44 {
        "Vibrant"
    } else if warm_votes > cool_votes.saturating_mul(12) / 10 && warm_votes > 400 {
        "Warm"
    } else if cool_votes > warm_votes.saturating_mul(12) / 10 && cool_votes > 400 {
        "Cool"
    } else {
        "Neutral"
    };

    ImageVisualMetrics {
        blur_score,
        dominant_color,
        color_bucket: color_bucket.to_string(),
        brightness: mean_l as f32,
        contrast,
    }
}

fn preprocess_single_clip_image(
    bytes: &[u8],
    out_tensor: &mut [f32],
) -> Option<ImageVisualMetrics> {
    if bytes.is_empty() || out_tensor.len() != CLIP_TENSOR_LEN {
        return None;
    }

    let decoded = image::load_from_memory(bytes).ok()?;
    let (w, h) = (decoded.width(), decoded.height());
    if w == 0 || h == 0 {
        return None;
    }

    let (new_w, new_h) = if w < h {
        (
            CLIP_IMAGE_SIZE,
            CLIP_IMAGE_SIZE.max(((h as f64 * CLIP_IMAGE_SIZE as f64) / w as f64).round() as u32),
        )
    } else {
        (
            CLIP_IMAGE_SIZE.max(((w as f64 * CLIP_IMAGE_SIZE as f64) / h as f64).round() as u32),
            CLIP_IMAGE_SIZE,
        )
    };

    let resized = decoded.resize_exact(new_w, new_h, image::imageops::FilterType::Triangle);
    let left = (new_w.saturating_sub(CLIP_IMAGE_SIZE)) / 2;
    let top = (new_h.saturating_sub(CLIP_IMAGE_SIZE)) / 2;
    let cropped = resized
        .crop_imm(left, top, CLIP_IMAGE_SIZE, CLIP_IMAGE_SIZE)
        .to_rgb8();

    let metrics = compute_visual_metrics(&cropped);

    let inv_std_r = 1.0f32 / CLIP_STD[0];
    let inv_std_g = 1.0f32 / CLIP_STD[1];
    let inv_std_b = 1.0f32 / CLIP_STD[2];
    let inv_255 = 1.0f32 / 255.0f32;

    let (r_plane, rest) = out_tensor.split_at_mut(CLIP_PLANE_LEN);
    let (g_plane, b_plane) = rest.split_at_mut(CLIP_PLANE_LEN);

    for (idx, px) in cropped.pixels().enumerate() {
        let r = px[0] as f32 * inv_255;
        let g = px[1] as f32 * inv_255;
        let b = px[2] as f32 * inv_255;
        r_plane[idx] = (r - CLIP_MEAN[0]) * inv_std_r;
        g_plane[idx] = (g - CLIP_MEAN[1]) * inv_std_g;
        b_plane[idx] = (b - CLIP_MEAN[2]) * inv_std_b;
    }

    Some(metrics)
}

/// Multi-threaded native CLIP ViT-B/32 NCHW preprocessing using `image` + `rayon`.
/// Writes planar float32 tensors `[count, 3, 224, 224]` directly into `out_tensors_ptr`.
/// Returns number of successfully decoded images, or `-1` on invalid pointers/panic.
#[unsafe(no_mangle)]
pub extern "C" fn lancedb_preprocess_clip_batch(
    data_ptr: *const u8,
    offsets_ptr: *const i32,
    lengths_ptr: *const i32,
    count: i32,
    out_tensors_ptr: *mut f32,
    out_valid_ptr: *mut u8,
) -> i32 {
    let result = panic::catch_unwind(AssertUnwindSafe(|| {
        if count <= 0 {
            return 0;
        }
        if data_ptr.is_null()
            || offsets_ptr.is_null()
            || lengths_ptr.is_null()
            || out_tensors_ptr.is_null()
            || out_valid_ptr.is_null()
        {
            return -1;
        }

        let n = count as usize;
        let offsets = unsafe { std::slice::from_raw_parts(offsets_ptr, n) };
        let lengths = unsafe { std::slice::from_raw_parts(lengths_ptr, n) };

        let mut total_data_len: usize = 0;
        for i in 0..n {
            if offsets[i] < 0 || lengths[i] < 0 {
                return -1;
            }
            let end = match (offsets[i] as usize).checked_add(lengths[i] as usize) {
                Some(e) => e,
                None => return -1,
            };
            if end > total_data_len {
                total_data_len = end;
            }
        }

        let data = unsafe { std::slice::from_raw_parts(data_ptr, total_data_len) };
        let out_tensors = unsafe { std::slice::from_raw_parts_mut(out_tensors_ptr, n * CLIP_TENSOR_LEN) };
        let out_valid = unsafe { std::slice::from_raw_parts_mut(out_valid_ptr, n) };

        let slices: Vec<&[u8]> = (0..n)
            .map(|i| {
                let start = offsets[i] as usize;
                let end = start + lengths[i] as usize;
                &data[start..end]
            })
            .collect();

        if n > 1 {
            use rayon::prelude::*;
            out_tensors
                .par_chunks_exact_mut(CLIP_TENSOR_LEN)
                .zip(out_valid.par_iter_mut())
                .zip(slices.par_iter())
                .for_each(|((tensor_slot, valid_slot), img_bytes)| {
                    *valid_slot = if preprocess_single_clip_image(img_bytes, tensor_slot).is_some() {
                        1
                    } else {
                        0
                    };
                });
        } else {
            out_valid[0] = if preprocess_single_clip_image(
                slices[0],
                &mut out_tensors[..CLIP_TENSOR_LEN],
            )
            .is_some()
            {
                1
            } else {
                0
            };
        }

        out_valid.iter().map(|&v| v as i32).sum()
    }));

    result.unwrap_or(-1)
}

/// Single-pass multi-threaded CLIP preprocessing + visual quality/color metrics JSON export.
#[unsafe(no_mangle)]
pub extern "C" fn lancedb_analyze_clip_batch(
    data_ptr: *const u8,
    offsets_ptr: *const i32,
    lengths_ptr: *const i32,
    count: i32,
    out_tensors_ptr: *mut f32,
    out_valid_ptr: *mut u8,
) -> *mut c_char {
    ffi_guard(|| {
        if count <= 0 {
            return Ok(json!({ "valid_count": 0, "metrics": [] }));
        }
        if data_ptr.is_null()
            || offsets_ptr.is_null()
            || lengths_ptr.is_null()
            || out_tensors_ptr.is_null()
            || out_valid_ptr.is_null()
        {
            return Err("Null pointer passed to lancedb_analyze_clip_batch".to_string());
        }

        let n = count as usize;
        let offsets = unsafe { std::slice::from_raw_parts(offsets_ptr, n) };
        let lengths = unsafe { std::slice::from_raw_parts(lengths_ptr, n) };

        let mut total_data_len: usize = 0;
        for i in 0..n {
            if offsets[i] < 0 || lengths[i] < 0 {
                return Err("Negative offset/length in batch".to_string());
            }
            let end = (offsets[i] as usize)
                .checked_add(lengths[i] as usize)
                .ok_or_else(|| "Offset overflow in batch".to_string())?;
            if end > total_data_len {
                total_data_len = end;
            }
        }

        let data = unsafe { std::slice::from_raw_parts(data_ptr, total_data_len) };
        let out_tensors =
            unsafe { std::slice::from_raw_parts_mut(out_tensors_ptr, n * CLIP_TENSOR_LEN) };
        let out_valid = unsafe { std::slice::from_raw_parts_mut(out_valid_ptr, n) };

        let slices: Vec<&[u8]> = (0..n)
            .map(|i| {
                let start = offsets[i] as usize;
                let end = start + lengths[i] as usize;
                &data[start..end]
            })
            .collect();

        let mut metrics: Vec<Option<ImageVisualMetrics>> = vec![None; n];
        if n > 1 {
            use rayon::prelude::*;
            out_tensors
                .par_chunks_exact_mut(CLIP_TENSOR_LEN)
                .zip(out_valid.par_iter_mut())
                .zip(metrics.par_iter_mut())
                .zip(slices.par_iter())
                .for_each(|(((tensor_slot, valid_slot), metric_slot), img_bytes)| {
                    if let Some(m) = preprocess_single_clip_image(img_bytes, tensor_slot) {
                        *valid_slot = 1;
                        *metric_slot = Some(m);
                    } else {
                        *valid_slot = 0;
                        *metric_slot = None;
                    }
                });
        } else if let Some(m) =
            preprocess_single_clip_image(slices[0], &mut out_tensors[..CLIP_TENSOR_LEN])
        {
            out_valid[0] = 1;
            metrics[0] = Some(m);
        } else {
            out_valid[0] = 0;
        }

        let valid_count: i32 = out_valid.iter().map(|&v| v as i32).sum();
        Ok(json!({ "valid_count": valid_count, "metrics": metrics }))
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn lancedb_upsert_photo_insights(
    handle: i64,
    insights_json: *const c_char,
) -> *mut c_char {
    ffi_guard(|| {
        let ctx = get_context(handle)?;
        let raw = cstr_to_str(insights_json)?;
        let metas: Vec<PhotoInsightMeta> = serde_json::from_str(&raw)
            .map_err(|e| format!("Invalid photo_insights JSON: {e}"))?;
        if metas.is_empty() {
            return Ok(json!({ "upserted": 0 }));
        }

        let schema = insights_schema();
        let batch = build_insights_batch(&metas)?;
        let reader = RecordBatchIterator::new(vec![Ok(batch)].into_iter(), schema);

        runtime().block_on(async {
            let table = ensure_table(&ctx.conn, INSIGHTS_TABLE, insights_schema()).await?;
            let mut merge = table.merge_insert(&["media_id"]);
            merge
                .when_matched_update_all(None)
                .when_not_matched_insert_all();
            merge
                .execute(Box::new(reader))
                .await
                .map_err(|e| format!("Failed merge_insert on photo_insights: {e}"))?;
            Ok::<(), String>(())
        })?;

        Ok(json!({ "upserted": metas.len() }))
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn lancedb_get_all_insights(handle: i64) -> *mut c_char {
    ffi_guard(|| {
        let ctx = get_context(handle)?;
        let rows = runtime().block_on(async {
            let table = ensure_table(&ctx.conn, INSIGHTS_TABLE, insights_schema()).await?;
            let batches: Vec<RecordBatch> = table
                .query()
                .execute()
                .await
                .map_err(|e| format!("Failed querying photo_insights: {e}"))?
                .try_collect()
                .await
                .map_err(|e| format!("Failed collecting photo_insights: {e}"))?;

            let mut out = Vec::new();
            for batch in batches {
                let ids = col_str(&batch, "media_id")?;
                let ocrs = col_str(&batch, "ocr_text")?;
                let blurs = col_f32(&batch, "blur_score")?;
                let aesthetics = col_f32(&batch, "aesthetic_score")?;
                let colors = col_i64(&batch, "dominant_color")?;
                let buckets = col_str(&batch, "color_bucket")?;
                let moods = col_str(&batch, "mood_tag")?;
                let tags = col_str(&batch, "auto_tags_json")?;
                let screenshots = col_bool(&batch, "is_screenshot")?;
                let updated = col_i64(&batch, "updated_at")?;

                for row in 0..batch.num_rows() {
                    out.push(json!({
                        "media_id": ids.value(row),
                        "ocr_text": ocrs.value(row),
                        "blur_score": blurs.value(row),
                        "aesthetic_score": aesthetics.value(row),
                        "dominant_color": colors.value(row),
                        "color_bucket": buckets.value(row),
                        "mood_tag": moods.value(row),
                        "auto_tags_json": tags.value(row),
                        "is_screenshot": screenshots.value(row),
                        "updated_at": updated.value(row),
                    }));
                }
            }
            Ok::<Vec<Value>, String>(out)
        })?;

        Ok(Value::Array(rows))
    })
}

fn build_ocr_snippet(text: &str, needle_lower: &str) -> String {
    let normalized = text.split_whitespace().collect::<Vec<_>>().join(" ");
    let lower = normalized.to_lowercase();
    if let Some(pos) = lower.find(needle_lower) {
        let start = normalized
            .char_indices()
            .take_while(|(i, _)| *i + 24 < pos)
            .last()
            .map(|(i, _)| i)
            .unwrap_or(0);
        let mut snippet: String = normalized[start..].chars().take(72).collect();
        if start > 0 {
            snippet.insert(0, '…');
        }
        if normalized[start..].chars().count() > 72 {
            snippet.push('…');
        }
        snippet
    } else {
        let mut snippet: String = normalized.chars().take(72).collect();
        if normalized.chars().count() > 72 {
            snippet.push('…');
        }
        snippet
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn lancedb_search_ocr(
    handle: i64,
    query: *const c_char,
    limit: i32,
) -> *mut c_char {
    ffi_guard(|| {
        let ctx = get_context(handle)?;
        let q = cstr_to_str(query)?.trim().to_lowercase();
        if q.is_empty() {
            return Ok(Value::Array(Vec::new()));
        }
        let tokens: Vec<&str> = q.split_whitespace().filter(|t| !t.is_empty()).collect();
        let max_hits = if limit <= 0 { 60usize } else { limit as usize };

        let hits = runtime().block_on(async {
            let table = ensure_table(&ctx.conn, INSIGHTS_TABLE, insights_schema()).await?;
            let batches: Vec<RecordBatch> = table
                .query()
                .select(Select::columns(&["media_id", "ocr_text"]))
                .execute()
                .await
                .map_err(|e| format!("Failed scanning OCR text: {e}"))?
                .try_collect()
                .await
                .map_err(|e| format!("Failed collecting OCR text: {e}"))?;

            let mut out = Vec::new();
            for batch in batches {
                let ids = col_str(&batch, "media_id")?;
                let ocrs = col_str(&batch, "ocr_text")?;
                for row in 0..batch.num_rows() {
                    let ocr = ocrs.value(row);
                    if ocr.is_empty() {
                        continue;
                    }
                    let lower = ocr.to_lowercase();
                    if tokens.iter().all(|tok| lower.contains(tok)) {
                        let first_tok = tokens.first().copied().unwrap_or(&q);
                        out.push(json!({
                            "media_id": ids.value(row),
                            "snippet": build_ocr_snippet(ocr, first_tok),
                        }));
                        if out.len() >= max_hits {
                            return Ok::<Vec<Value>, String>(out);
                        }
                    }
                }
            }
            Ok::<Vec<Value>, String>(out)
        })?;

        Ok(Value::Array(hits))
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn lancedb_find_duplicates(
    handle: i64,
    similarity_threshold: f32,
    max_groups: i32,
) -> *mut c_char {
    ffi_guard(|| {
        let ctx = get_context(handle)?;
        let thresh = similarity_threshold.clamp(0.70, 0.999);
        let limit_groups = if max_groups <= 0 { 60usize } else { max_groups as usize };

        let rows: Vec<(String, Vec<f32>)> = runtime().block_on(async {
            let table = open_table_checked(&ctx.conn, PHOTOS_TABLE).await?;
            let batches: Vec<RecordBatch> = table
                .query()
                .select(Select::columns(&["media_id", "vector"]))
                .execute()
                .await
                .map_err(|e| format!("Failed reading photo vectors: {e}"))?
                .try_collect()
                .await
                .map_err(|e| format!("Failed collecting photo vectors: {e}"))?;

            let mut list = Vec::new();
            for batch in batches {
                let ids = col_str(&batch, "media_id")?;
                let vecs = col_fsl(&batch, "vector")?;
                for row in 0..batch.num_rows() {
                    let arr = vecs.value(row);
                    let f32_arr = arr
                        .as_any()
                        .downcast_ref::<Float32Array>()
                        .ok_or_else(|| "Vector column values are not Float32Array".to_string())?;
                    list.push((ids.value(row).to_string(), f32_arr.values().to_vec()));
                }
            }
            Ok::<Vec<(String, Vec<f32>)>, String>(list)
        })?;

        let n = rows.len();
        if n < 2 {
            return Ok(Value::Array(Vec::new()));
        }

        // Parallel upper-triangle cosine similarity scan using rayon
        use rayon::prelude::*;
        let matched_edges: Vec<(usize, usize, f32)> = (0..n)
            .into_par_iter()
            .flat_map_iter(|i| {
                let vi = &rows[i].1;
                let rows_ref = &rows;
                ((i + 1)..n).filter_map(move |j| {
                    let sim = dot_product(vi, &rows_ref[j].1);
                    if sim >= thresh {
                        Some((i, j, sim))
                    } else {
                        None
                    }
                })
            })
            .collect();

        if matched_edges.is_empty() {
            return Ok(Value::Array(Vec::new()));
        }

        let mut dsu = DisjointSet::new(n);
        for &(a, b, _) in &matched_edges {
            dsu.union(a, b);
        }

        let mut groups_map: HashMap<usize, (Vec<usize>, f32)> = HashMap::new();
        for &(a, b, sim) in &matched_edges {
            let root = dsu.find(a);
            let entry = groups_map.entry(root).or_insert_with(|| (Vec::new(), sim));
            if sim > entry.1 {
                entry.1 = sim;
            }
            if !entry.0.contains(&a) {
                entry.0.push(a);
            }
            if !entry.0.contains(&b) {
                entry.0.push(b);
            }
        }

        let mut groups: Vec<(Vec<String>, f32)> = groups_map
            .into_values()
            .filter(|(members, _)| members.len() >= 2)
            .map(|(members, max_sim)| {
                let ids = members.into_iter().map(|idx| rows[idx].0.clone()).collect();
                (ids, max_sim)
            })
            .collect();

        groups.sort_by(|a, b| {
            b.0.len()
                .cmp(&a.0.len())
                .then_with(|| b.1.partial_cmp(&a.1).unwrap_or(std::cmp::Ordering::Equal))
        });
        groups.truncate(limit_groups);

        let out: Vec<Value> = groups
            .into_iter()
            .enumerate()
            .map(|(idx, (media_ids, max_sim))| {
                json!({
                    "group_id": format!("dup_{idx}"),
                    "media_ids": media_ids,
                    "max_similarity": max_sim,
                })
            })
            .collect();

        Ok(Value::Array(out))
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn lancedb_upsert_faces(
    handle: i64,
    faces_json: *const c_char,
    vectors_ptr: *const f32,
    count: i32,
    dim: i32,
) -> *mut c_char {
    ffi_guard(|| {
        let ctx = get_context(handle)?;
        if count <= 0 {
            return Ok(json!({ "upserted": 0 }));
        }
        if dim != FACE_EMBEDDING_DIM {
            return Err(format!("Expected face dim {FACE_EMBEDDING_DIM}, got {dim}"));
        }
        if vectors_ptr.is_null() {
            return Err("Null face vectors pointer".to_string());
        }

        let json_str = cstr_to_str(faces_json)?;
        let metas: Vec<FaceMeta> =
            serde_json::from_str(&json_str).map_err(|e| format!("Invalid faces JSON: {e}"))?;
        if metas.len() != count as usize {
            return Err("Face metadata count does not match vector count".to_string());
        }

        let total_floats = (count as usize) * (dim as usize);
        let vec_slice = unsafe { std::slice::from_raw_parts(vectors_ptr, total_floats) };
        let schema = faces_schema(dim);
        let batch = build_faces_batch(&metas, vec_slice, dim)?;
        let reader = RecordBatchIterator::new(vec![Ok(batch)].into_iter(), schema);

        runtime().block_on(async {
            let table = ensure_table(&ctx.conn, FACES_TABLE, faces_schema(dim)).await?;
            let mut merge = table.merge_insert(&["face_id"]);
            merge
                .when_matched_update_all(None)
                .when_not_matched_insert_all();
            merge
                .execute(Box::new(reader))
                .await
                .map_err(|e| format!("Failed merge_insert on faces: {e}"))?;
            Ok::<(), String>(())
        })?;

        Ok(json!({ "upserted": metas.len() }))
    })
}

async fn load_all_faces(conn: &Connection) -> Result<(Vec<FaceMeta>, Vec<f32>), String> {
    let table = ensure_table(conn, FACES_TABLE, faces_schema(FACE_EMBEDDING_DIM)).await?;
    let batches: Vec<RecordBatch> = table
        .query()
        .execute()
        .await
        .map_err(|e| format!("Failed querying faces table: {e}"))?
        .try_collect()
        .await
        .map_err(|e| format!("Failed collecting faces table: {e}"))?;

    let mut metas = Vec::new();
    let mut flat_vecs = Vec::new();
    for batch in batches {
        let face_ids = col_str(&batch, "face_id")?;
        let media_ids = col_str(&batch, "media_id")?;
        let bxs = col_f32(&batch, "bbox_x")?;
        let bys = col_f32(&batch, "bbox_y")?;
        let bws = col_f32(&batch, "bbox_w")?;
        let bhs = col_f32(&batch, "bbox_h")?;
        let confs = col_f32(&batch, "confidence")?;
        let cids = col_str(&batch, "cluster_id")?;
        let names = col_str(&batch, "person_name")?;
        let vecs = col_fsl(&batch, "vector")?;

        for row in 0..batch.num_rows() {
            metas.push(FaceMeta {
                face_id: face_ids.value(row).to_string(),
                media_id: media_ids.value(row).to_string(),
                bbox_x: bxs.value(row),
                bbox_y: bys.value(row),
                bbox_w: bws.value(row),
                bbox_h: bhs.value(row),
                confidence: confs.value(row),
                cluster_id: cids.value(row).to_string(),
                person_name: names.value(row).to_string(),
            });
            let arr = vecs.value(row);
            let f32_arr = arr
                .as_any()
                .downcast_ref::<Float32Array>()
                .ok_or_else(|| "Face vector values are not Float32Array".to_string())?;
            flat_vecs.extend_from_slice(f32_arr.values());
        }
    }

    Ok((metas, flat_vecs))
}

#[unsafe(no_mangle)]
pub extern "C" fn lancedb_cluster_faces(
    handle: i64,
    similarity_threshold: f32,
) -> *mut c_char {
    ffi_guard(|| {
        let ctx = get_context(handle)?;
        let thresh = similarity_threshold.clamp(0.20, 0.95);
        let dim = FACE_EMBEDDING_DIM as usize;

        let summary = runtime().block_on(async {
            let (mut metas, flat_vecs) = load_all_faces(&ctx.conn).await?;
            let n = metas.len();
            if n == 0 {
                return Ok::<Value, String>(json!({ "clusters": 0, "total_faces": 0 }));
            }

            let mut dsu = DisjointSet::new(n);
            for i in 0..n {
                let vi = &flat_vecs[i * dim..(i + 1) * dim];
                for j in (i + 1)..n {
                    let vj = &flat_vecs[j * dim..(j + 1) * dim];
                    if dot_product(vi, vj) >= thresh {
                        dsu.union(i, j);
                    }
                }
            }

            let mut members_by_root: HashMap<usize, Vec<usize>> = HashMap::new();
            for i in 0..n {
                members_by_root.entry(dsu.find(i)).or_default().push(i);
            }

            let mut cluster_count = 0usize;
            for (_, members) in members_by_root {
                cluster_count += 1;
                // Preserve any existing user-assigned person_name and cluster_id
                let named_id = members
                    .iter()
                    .find(|&&i| !metas[i].person_name.trim().is_empty())
                    .map(|&i| (metas[i].cluster_id.clone(), metas[i].person_name.clone()));

                let (cid, pname) = if let Some((existing_cid, existing_name)) = named_id {
                    let safe_cid = if existing_cid.trim().is_empty() {
                        format!("person_{}", cluster_count)
                    } else {
                        existing_cid
                    };
                    (safe_cid, existing_name)
                } else {
                    let first_existing = members
                        .iter()
                        .find(|&&i| !metas[i].cluster_id.trim().is_empty())
                        .map(|&i| metas[i].cluster_id.clone());
                    let cid = first_existing
                        .unwrap_or_else(|| format!("person_{}", metas[members[0]].face_id));
                    (cid, String::new())
                };

                for &i in &members {
                    metas[i].cluster_id = cid.clone();
                    metas[i].person_name = pname.clone();
                }
            }

            let table = ensure_table(&ctx.conn, FACES_TABLE, faces_schema(FACE_EMBEDDING_DIM)).await?;
            let schema = faces_schema(FACE_EMBEDDING_DIM);
            let batch = build_faces_batch(&metas, &flat_vecs, FACE_EMBEDDING_DIM)?;
            let reader = RecordBatchIterator::new(vec![Ok(batch)].into_iter(), schema);
            let mut merge = table.merge_insert(&["face_id"]);
            merge
                .when_matched_update_all(None)
                .when_not_matched_insert_all();
            merge
                .execute(Box::new(reader))
                .await
                .map_err(|e| format!("Failed persisting clustered faces: {e}"))?;

            Ok::<Value, String>(json!({ "clusters": cluster_count, "total_faces": n }))
        })?;

        Ok(summary)
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn lancedb_list_people(handle: i64) -> *mut c_char {
    ffi_guard(|| {
        let ctx = get_context(handle)?;
        let people = runtime().block_on(async {
            let (metas, _) = load_all_faces(&ctx.conn).await?;
            let mut map: HashMap<String, Vec<FaceMeta>> = HashMap::new();
            for m in metas {
                let cid = if m.cluster_id.trim().is_empty() {
                    format!("person_{}", m.face_id)
                } else {
                    m.cluster_id.clone()
                };
                map.entry(cid).or_default().push(m);
            }

            let mut out: Vec<(usize, bool, Value)> = Vec::new();
            for (cid, mut faces) in map {
                faces.sort_by(|a, b| {
                    b.confidence
                        .partial_cmp(&a.confidence)
                        .unwrap_or(std::cmp::Ordering::Equal)
                });
                let cover = &faces[0];
                let name = faces
                    .iter()
                    .find(|f| !f.person_name.trim().is_empty())
                    .map(|f| f.person_name.clone())
                    .unwrap_or_default();
                let is_named = !name.is_empty();

                let mut seen = std::collections::HashSet::new();
                let mut media_ids = Vec::new();
                for f in &faces {
                    if seen.insert(f.media_id.clone()) {
                        media_ids.push(f.media_id.clone());
                    }
                }
                let photo_count = media_ids.len();

                out.push((
                    photo_count,
                    is_named,
                    json!({
                        "cluster_id": cid,
                        "person_name": name,
                        "photo_count": photo_count,
                        "cover_media_id": cover.media_id,
                        "cover_bbox_x": cover.bbox_x,
                        "cover_bbox_y": cover.bbox_y,
                        "cover_bbox_w": cover.bbox_w,
                        "cover_bbox_h": cover.bbox_h,
                        "media_ids": media_ids,
                    }),
                ));
            }

            out.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| b.0.cmp(&a.0)));
            Ok::<Vec<Value>, String>(out.into_iter().map(|(_, _, v)| v).collect())
        })?;

        Ok(Value::Array(people))
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn lancedb_rename_person(
    handle: i64,
    cluster_id: *const c_char,
    new_name: *const c_char,
) -> *mut c_char {
    ffi_guard(|| {
        let ctx = get_context(handle)?;
        let cid = escape_sql_str(&cstr_to_str(cluster_id)?);
        let name = escape_sql_str(cstr_to_str(new_name)?.trim());

        runtime().block_on(async {
            let table = ensure_table(&ctx.conn, FACES_TABLE, faces_schema(FACE_EMBEDDING_DIM)).await?;
            table
                .update()
                .only_if(format!("cluster_id = '{cid}'"))
                .column("person_name", format!("'{name}'"))
                .execute()
                .await
                .map_err(|e| format!("Failed renaming person cluster: {e}"))?;
            Ok::<(), String>(())
        })?;

        Ok(json!({ "renamed": true }))
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn lancedb_merge_people(
    handle: i64,
    source_cluster_id: *const c_char,
    target_cluster_id: *const c_char,
) -> *mut c_char {
    ffi_guard(|| {
        let ctx = get_context(handle)?;
        let src_raw = cstr_to_str(source_cluster_id)?;
        let dst_raw = cstr_to_str(target_cluster_id)?;
        if src_raw == dst_raw {
            return Ok(json!({ "merged": false }));
        }
        let src = escape_sql_str(&src_raw);
        let dst = escape_sql_str(&dst_raw);

        runtime().block_on(async {
            let (metas, _) = load_all_faces(&ctx.conn).await?;
            let target_name = metas
                .iter()
                .find(|m| m.cluster_id == dst_raw && !m.person_name.trim().is_empty())
                .map(|m| m.person_name.clone())
                .unwrap_or_default();
            let esc_name = escape_sql_str(&target_name);

            let table = ensure_table(&ctx.conn, FACES_TABLE, faces_schema(FACE_EMBEDDING_DIM)).await?;
            table
                .update()
                .only_if(format!("cluster_id = '{src}'"))
                .column("cluster_id", format!("'{dst}'"))
                .column("person_name", format!("'{esc_name}'"))
                .execute()
                .await
                .map_err(|e| format!("Failed merging people clusters: {e}"))?;
            Ok::<(), String>(())
        })?;

        Ok(json!({ "merged": true }))
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn unit_vec(axis: usize) -> Vec<f32> {
        let mut v = vec![0.0f32; EMBEDDING_DIM as usize];
        v[axis] = 1.0;
        v
    }

    fn take_json(ptr: *mut c_char) -> Value {
        assert!(!ptr.is_null());
        let s = unsafe { CStr::from_ptr(ptr) }.to_str().unwrap().to_string();
        lancedb_free_string(ptr);
        serde_json::from_str(&s).unwrap()
    }

    #[test]
    fn end_to_end_lancedb_ffi_pipeline() {
        let temp_dir = std::env::temp_dir().join(format!(
            "lumina_lancedb_test_{}",
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        let dir_c = CString::new(temp_dir.to_string_lossy().as_ref()).unwrap();

        let open_res = take_json(lancedb_open(dir_c.as_ptr()));
        assert_eq!(open_res["ok"], true, "open failed: {open_res}");
        let handle = open_res["data"]["handle"].as_i64().unwrap();

        // 1. Seed two smart folders (axis 0 = documents, axis 1 = scenery)
        let folders = vec![
            SmartFolderMeta {
                folder_id: "documents".into(),
                name: "Documents".into(),
                prompt: "a photo of a document".into(),
                icon_name: "description".into(),
                color_hex: 0xFFE8C58E,
                is_system: true,
                sort_order: 0,
            },
            SmartFolderMeta {
                folder_id: "scenery".into(),
                name: "Scenery".into(),
                prompt: "a photo of nature scenery".into(),
                icon_name: "landscape".into(),
                color_hex: 0xFF7AD7F0,
                is_system: true,
                sort_order: 1,
            },
        ];
        let mut f_vecs = unit_vec(0);
        f_vecs.extend(unit_vec(1));
        let f_json = CString::new(serde_json::to_string(&folders).unwrap()).unwrap();
        let uf_res = take_json(lancedb_upsert_smart_folders(
            handle,
            f_json.as_ptr(),
            f_vecs.as_ptr(),
            2,
            EMBEDDING_DIM,
        ));
        assert_eq!(uf_res["ok"], true, "upsert folders failed: {uf_res}");

        // 2. Upsert 3 photos: p1 (axis 0), p2 (axis 2), p3 (axis 2, manual locked to documents)
        let photos = vec![
            PhotoMeta {
                media_id: "p1".into(),
                title: "receipt.jpg".into(),
                album_name: "Camera".into(),
                width: 1080,
                height: 1920,
                created_at: 100,
                modified_at: 100,
                smart_folder_id: "documents".into(),
                smart_score: 1.0,
                is_manual_folder: false,
                is_favorite: false,
            },
            PhotoMeta {
                media_id: "p2".into(),
                title: "dog.jpg".into(),
                album_name: "Camera".into(),
                width: 1080,
                height: 1080,
                created_at: 200,
                modified_at: 200,
                smart_folder_id: "scenery".into(),
                smart_score: 0.10,
                is_manual_folder: false,
                is_favorite: true,
            },
            PhotoMeta {
                media_id: "p3".into(),
                title: "locked_dog.jpg".into(),
                album_name: "Downloads".into(),
                width: 1080,
                height: 1080,
                created_at: 300,
                modified_at: 300,
                smart_folder_id: "documents".into(),
                smart_score: 0.95,
                is_manual_folder: true,
                is_favorite: false,
            },
        ];
        let mut p_vecs = unit_vec(0);
        p_vecs.extend(unit_vec(2));
        p_vecs.extend(unit_vec(2));
        let p_json = CString::new(serde_json::to_string(&photos).unwrap()).unwrap();
        let up_res = take_json(lancedb_upsert_photos(
            handle,
            p_json.as_ptr(),
            p_vecs.as_ptr(),
            3,
            EMBEDDING_DIM,
        ));
        assert_eq!(up_res["ok"], true, "upsert photos failed: {up_res}");

        // 3. Vector search on axis 0 -> p1 top hit with similarity > 0.99
        let q = unit_vec(0);
        let vs_res = take_json(lancedb_vector_search(
            handle,
            q.as_ptr(),
            EMBEDDING_DIM,
            3,
            std::ptr::null(),
        ));
        assert_eq!(vs_res["ok"], true, "vector search failed: {vs_res}");
        let hits = vs_res["data"].as_array().unwrap();
        assert_eq!(hits[0]["media_id"], "p1");
        assert!(hits[0]["similarity"].as_f64().unwrap() > 0.99);

        // 4. Add custom smart folder "pets" at axis 2 and reclassify!
        let custom = vec![SmartFolderMeta {
            folder_id: "pets".into(),
            name: "Pets".into(),
            prompt: "a photo of a dog".into(),
            icon_name: "pets".into(),
            color_hex: 0xFF9B8CFF,
            is_system: false,
            sort_order: 2,
        }];
        let c_vec = unit_vec(2);
        let c_json = CString::new(serde_json::to_string(&custom).unwrap()).unwrap();
        assert_eq!(
            take_json(lancedb_upsert_smart_folders(
                handle,
                c_json.as_ptr(),
                c_vec.as_ptr(),
                1,
                EMBEDDING_DIM
            ))["ok"],
            true
        );

        let rec_res = take_json(lancedb_reclassify_all_photos(handle));
        assert_eq!(rec_res["ok"], true, "reclassify failed: {rec_res}");
        assert_eq!(rec_res["data"]["reclassified"], 1); // Only p2 updated; p1 stays documents; p3 is manual!

        let snap_res = take_json(lancedb_get_index_snapshot(handle));
        assert_eq!(snap_res["ok"], true);
        let snap_photos = snap_res["data"]["photos"].as_array().unwrap();
        let p2_row = snap_photos.iter().find(|r| r["media_id"] == "p2").unwrap();
        let p3_row = snap_photos.iter().find(|r| r["media_id"] == "p3").unwrap();
        assert_eq!(p2_row["smart_folder_id"], "pets");
        assert_eq!(p3_row["smart_folder_id"], "documents"); // manual lock preserved

        // 5. Delete p3 and compact
        let del_ids = CString::new(r#"["p3"]"#).unwrap();
        assert_eq!(take_json(lancedb_delete_photos(handle, del_ids.as_ptr()))["ok"], true);

        let cmp_res = take_json(lancedb_compact(handle));
        assert_eq!(cmp_res["ok"], true, "compact failed: {cmp_res}");
        assert!(cmp_res["data"]["storage_bytes"].as_u64().unwrap() > 0);

        assert_eq!(take_json(lancedb_close(handle))["ok"], true);
        let _ = std::fs::remove_dir_all(temp_dir);
    }

    #[test]
    fn clip_batch_preprocessor_validates_tensor_and_handles_corrupt_bytes() {
        use std::io::Cursor;

        let solid = image::RgbImage::from_pixel(32, 48, image::Rgb([255, 0, 128]));
        let mut png_bytes = Vec::new();
        solid
            .write_to(&mut Cursor::new(&mut png_bytes), image::ImageFormat::Png)
            .unwrap();
        let corrupt_bytes = b"not a valid image";

        let mut combined = Vec::with_capacity(png_bytes.len() + corrupt_bytes.len());
        let off0 = 0i32;
        let len0 = png_bytes.len() as i32;
        combined.extend_from_slice(&png_bytes);
        let off1 = combined.len() as i32;
        let len1 = corrupt_bytes.len() as i32;
        combined.extend_from_slice(corrupt_bytes);

        let offsets = [off0, off1];
        let lengths = [len0, len1];
        let mut out_tensors = vec![0.0f32; 2 * CLIP_TENSOR_LEN];
        let mut out_valid = [0u8; 2];

        let valid_count = lancedb_preprocess_clip_batch(
            combined.as_ptr(),
            offsets.as_ptr(),
            lengths.as_ptr(),
            2,
            out_tensors.as_mut_ptr(),
            out_valid.as_mut_ptr(),
        );

        assert_eq!(valid_count, 1);
        assert_eq!(out_valid, [1, 0]);

        let expected_r = (1.0f32 - CLIP_MEAN[0]) / CLIP_STD[0];
        let expected_g = (0.0f32 - CLIP_MEAN[1]) / CLIP_STD[1];
        let expected_b = (128.0f32 / 255.0f32 - CLIP_MEAN[2]) / CLIP_STD[2];

        assert!((out_tensors[0] - expected_r).abs() < 1e-4);
        assert!((out_tensors[CLIP_PLANE_LEN] - expected_g).abs() < 1e-4);
        assert!((out_tensors[2 * CLIP_PLANE_LEN] - expected_b).abs() < 1e-4);
    }

    #[test]
    fn phase2_insights_ocr_duplicates_and_faces_lifecycle() {
        use std::io::Cursor;

        let temp_dir = std::env::temp_dir().join(format!(
            "lumina_phase2_test_{}",
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        let dir_c = CString::new(temp_dir.to_string_lossy().as_ref()).unwrap();
        let handle = take_json(lancedb_open(dir_c.as_ptr()))["data"]["handle"]
            .as_i64()
            .unwrap();

        // 1. Analyze clip batch metrics
        let warm = image::RgbImage::from_pixel(32, 32, image::Rgb([230, 120, 40]));
        let mut png_bytes = Vec::new();
        warm.write_to(&mut Cursor::new(&mut png_bytes), image::ImageFormat::Png)
            .unwrap();
        let offsets = [0i32];
        let lengths = [png_bytes.len() as i32];
        let mut tensor = vec![0.0f32; CLIP_TENSOR_LEN];
        let mut valid = [0u8; 1];
        let ana = take_json(lancedb_analyze_clip_batch(
            png_bytes.as_ptr(),
            offsets.as_ptr(),
            lengths.as_ptr(),
            1,
            tensor.as_mut_ptr(),
            valid.as_mut_ptr(),
        ));
        assert_eq!(ana["ok"], true);
        assert_eq!(ana["data"]["valid_count"], 1);
        assert_eq!(valid[0], 1);
        assert!(ana["data"]["metrics"][0]["color_bucket"].is_string());

        // 2. Insights + OCR search
        let insights = vec![PhotoInsightMeta {
            media_id: "doc1".into(),
            ocr_text: "WiFi Password LuminaGuest2026 Invoice 450".into(),
            blur_score: 0.85,
            aesthetic_score: 0.62,
            dominant_color: 0xFFE8C58E,
            color_bucket: "Warm".into(),
            mood_tag: "Minimalist".into(),
            auto_tags_json: r#"["Minimalist","Document"]"#.into(),
            is_screenshot: true,
            updated_at: 1000,
        }];
        let ins_c = CString::new(serde_json::to_string(&insights).unwrap()).unwrap();
        assert_eq!(
            take_json(lancedb_upsert_photo_insights(handle, ins_c.as_ptr()))["ok"],
            true
        );
        let ocr_q = CString::new("wifi 450").unwrap();
        let ocr_res = take_json(lancedb_search_ocr(handle, ocr_q.as_ptr(), 10));
        assert_eq!(ocr_res["ok"], true);
        assert_eq!(ocr_res["data"][0]["media_id"], "doc1");

        // 3. Duplicate finder (d1 and d2 nearly identical on axis 0)
        let dup_photos = vec![
            PhotoMeta {
                media_id: "d1".into(),
                title: "a.jpg".into(),
                album_name: "Cam".into(),
                width: 100,
                height: 100,
                created_at: 1,
                modified_at: 1,
                smart_folder_id: "scenery".into(),
                smart_score: 0.8,
                is_manual_folder: false,
                is_favorite: false,
            },
            PhotoMeta {
                media_id: "d2".into(),
                title: "b.jpg".into(),
                album_name: "Cam".into(),
                width: 100,
                height: 100,
                created_at: 2,
                modified_at: 2,
                smart_folder_id: "scenery".into(),
                smart_score: 0.8,
                is_manual_folder: false,
                is_favorite: false,
            },
            PhotoMeta {
                media_id: "d3".into(),
                title: "c.jpg".into(),
                album_name: "Cam".into(),
                width: 100,
                height: 100,
                created_at: 3,
                modified_at: 3,
                smart_folder_id: "scenery".into(),
                smart_score: 0.8,
                is_manual_folder: false,
                is_favorite: false,
            },
        ];
        let mut p_vecs = unit_vec(0);
        p_vecs.extend(unit_vec(0));
        p_vecs.extend(unit_vec(10));
        let p_json = CString::new(serde_json::to_string(&dup_photos).unwrap()).unwrap();
        assert_eq!(
            take_json(lancedb_upsert_photos(
                handle,
                p_json.as_ptr(),
                p_vecs.as_ptr(),
                3,
                EMBEDDING_DIM
            ))["ok"],
            true
        );
        let dup_res = take_json(lancedb_find_duplicates(handle, 0.95, 20));
        assert_eq!(dup_res["ok"], true);
        let groups = dup_res["data"].as_array().unwrap();
        assert_eq!(groups.len(), 1);
        assert_eq!(groups[0]["media_ids"].as_array().unwrap().len(), 2);

        // 4. Faces upsert -> cluster -> rename -> merge
        let face_unit = |axis: usize| -> Vec<f32> {
            let mut v = vec![0.0f32; FACE_EMBEDDING_DIM as usize];
            v[axis] = 1.0;
            v
        };
        let faces = vec![
            FaceMeta {
                face_id: "f1".into(),
                media_id: "d1".into(),
                bbox_x: 0.1,
                bbox_y: 0.1,
                bbox_w: 0.3,
                bbox_h: 0.3,
                confidence: 0.98,
                cluster_id: String::new(),
                person_name: String::new(),
            },
            FaceMeta {
                face_id: "f2".into(),
                media_id: "d2".into(),
                bbox_x: 0.2,
                bbox_y: 0.2,
                bbox_w: 0.3,
                bbox_h: 0.3,
                confidence: 0.90,
                cluster_id: String::new(),
                person_name: String::new(),
            },
            FaceMeta {
                face_id: "f3".into(),
                media_id: "d3".into(),
                bbox_x: 0.2,
                bbox_y: 0.2,
                bbox_w: 0.3,
                bbox_h: 0.3,
                confidence: 0.95,
                cluster_id: String::new(),
                person_name: String::new(),
            },
        ];
        let mut f_vecs = face_unit(0);
        f_vecs.extend(face_unit(0));
        f_vecs.extend(face_unit(5));
        let f_json = CString::new(serde_json::to_string(&faces).unwrap()).unwrap();
        assert_eq!(
            take_json(lancedb_upsert_faces(
                handle,
                f_json.as_ptr(),
                f_vecs.as_ptr(),
                3,
                FACE_EMBEDDING_DIM
            ))["ok"],
            true
        );

        let cl_res = take_json(lancedb_cluster_faces(handle, 0.45));
        assert_eq!(cl_res["ok"], true);
        assert_eq!(cl_res["data"]["clusters"], 2);

        let people_res = take_json(lancedb_list_people(handle));
        let ppl = people_res["data"].as_array().unwrap();
        assert_eq!(ppl.len(), 2);
        let c0 = ppl[0]["cluster_id"].as_str().unwrap();
        let c1 = ppl[1]["cluster_id"].as_str().unwrap();

        let c0_c = CString::new(c0).unwrap();
        let name_c = CString::new("Alex").unwrap();
        assert_eq!(
            take_json(lancedb_rename_person(handle, c0_c.as_ptr(), name_c.as_ptr()))["ok"],
            true
        );

        let c1_c = CString::new(c1).unwrap();
        assert_eq!(
            take_json(lancedb_merge_people(handle, c1_c.as_ptr(), c0_c.as_ptr()))["ok"],
            true
        );
        let people_after = take_json(lancedb_list_people(handle));
        let ppl_after = people_after["data"].as_array().unwrap();
        assert_eq!(ppl_after.len(), 1);
        assert_eq!(ppl_after[0]["person_name"], "Alex");
        assert_eq!(ppl_after[0]["photo_count"], 3);

        assert_eq!(take_json(lancedb_close(handle))["ok"], true);
        let _ = std::fs::remove_dir_all(temp_dir);
    }
}
