# from transformers import CLIPProcessor, CLIPModel
# from PIL import Image
# import torch
# import os

# # Load model once
# model = CLIPModel.from_pretrained("openai/clip-vit-base-patch32")
# processor = CLIPProcessor.from_pretrained("openai/clip-vit-base-patch32")

# # Folder path
# folder_path = "test images"

# # Candidate texts
# texts = ["a dog", "a cat", "a car", "a person", "a bus"]

# # Loop through all files
# for filename in os.listdir(folder_path):
#     if filename.lower().endswith((".png", ".jpg", ".jpeg", ".webp")):
#         image_path = os.path.join(folder_path, filename)
        
#         try:
#             image = Image.open(image_path).convert("RGB")
#         except:
#             print(f"Skipping {filename} (cannot open)")
#             continue

#         inputs = processor(
#             text=texts,
#             images=image,
#             return_tensors="pt",
#             padding=True
#         )

#         with torch.no_grad():
#             outputs = model(**inputs)

#         probs = outputs.logits_per_image.softmax(dim=1)

#         print(f"\n📷 {filename}")
#         for text, score in zip(texts, probs[0]):
#             print(f"{text}: {score.item():.4f}")


from transformers import CLIPProcessor, CLIPModel
from PIL import Image
import torch
import os


model = CLIPModel.from_pretrained("openai/clip-vit-base-patch32")
processor = CLIPProcessor.from_pretrained("openai/clip-vit-base-patch32")

folder_path = "test images"
texts = ["a dog", "a cat", "a car", "a person", "a bus"]

images = []
filenames = []

for filename in os.listdir(folder_path):
    if filename.lower().endswith((".png", ".jpg", ".jpeg", ".webp")):
        path = os.path.join(folder_path, filename)
        try:
            images.append(Image.open(path).convert("RGB"))
            filenames.append(filename)
        except:
            print(f"Skipping {filename}")

inputs = processor(
    text=texts,
    images=images,
    return_tensors="pt",
    padding=True
)

with torch.no_grad():
    outputs = model(**inputs)

probs = outputs.logits_per_image.softmax(dim=1)

for i, filename in enumerate(filenames):
    print(f"\n📷 {filename}")
    for text, score in zip(texts, probs[i]):
        print(f"{text}: {score.item():.4f}")                    