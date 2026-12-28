"""Pack a folder of Simulator screenshots into one small video, one frame per screenshot.

Usage: pack_frames.py <folder> <output.mp4>
"""

import sys
from pathlib import Path

import av
from PIL import Image

folder, output = Path(sys.argv[1]), sys.argv[2]
images = sorted(folder.glob("*.jpg"))
with av.open(output, "w") as container:
    stream = container.add_stream("libx264", rate=10, options={"crf": "14", "preset": "medium"})
    size = tuple(side // 4 * 2 for side in Image.open(images[0]).size)
    stream.cctx.width, stream.cctx.height = size
    stream.cctx.pix_fmt = "yuv420p"
    for path in images:
        image = Image.open(path).convert("RGB").resize(size, Image.Resampling.LANCZOS)
        container.mux(stream.encode(av.VideoFrame.from_image(image)))
    container.mux(stream.encode())
print(f"{len(images)} screenshots, {Path(output).stat().st_size} bytes")
