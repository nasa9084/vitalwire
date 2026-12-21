# Placeholder app icon (1024x1024, no alpha): a heartbeat line running into a wire with a plug, on a dark tile.
# Replace with the real design later. Usage: python3 tools/draw_placeholder_icon.py <out.png>
import sys
from PIL import Image, ImageDraw

size = 1024
bg, beat, wire = (22, 28, 40), (255, 82, 102), (120, 200, 255)
image = Image.new("RGB", (size, size), bg)
draw = ImageDraw.Draw(image)

# Heartbeat (ECG-like) line on the left half
pulse = [(130, 540), (300, 540), (350, 470), (400, 600), (460, 300), (530, 740), (590, 540), (640, 540)]
draw.line(pulse, fill=beat, width=46, joint="curve")

# The line turns into a wire that ends in a plug on the right
draw.line([(640, 540), (760, 540)], fill=wire, width=46)
draw.rounded_rectangle([760, 470, 880, 610], radius=24, fill=wire)
draw.rectangle([880, 495, 930, 515], fill=wire)
draw.rectangle([880, 565, 930, 585], fill=wire)
image.save(sys.argv[1])
