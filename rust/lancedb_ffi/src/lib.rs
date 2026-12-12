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
const PHOTOS_TABLE: &str = "photos";
const FOLDERS_TABLE: &str = "smart_folders";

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
            let table = open_table_checked(&ctx.conn, PHOTOS_TABLE).await?;
            for chunk in ids.chunks(200) {
                let predicate = build_in_clause("media_id", chunk);
                table
                    .delete(&predicate)
                    .await
                    .map_err(|e| format!("Failed deleting photos from LanceDB: {e}"))?;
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
            for name in [PHOTOS_TABLE, FOLDERS_TABLE] {
                let table = open_table_checked(&ctx.conn, name).await?;
                table
                    .optimize(OptimizeAction::All)
                    .await
                    .map_err(|e| format!("Failed optimizing table '{name}': {e}"))?;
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
}
