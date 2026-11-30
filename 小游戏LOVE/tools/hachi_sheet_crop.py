"""固定完整格取样：先隔离格外像素，再统一等比取样一次。"""
import math

import numpy as np
from PIL import Image


def sample_fixed_cell(rgba, box, target_size, scale, offset):
    """仅由固定网格/画布决定变换；不使用人物、头或五官框。"""
    height, width = rgba.shape[:2]
    x, y, x2, y2 = box
    target_width, target_height = target_size
    assert rgba.shape == (height, width, 4) and scale > 0
    # 像素中心的固定格归属；格外透明，滤波不能采到邻格皇冠/人物。
    left, right = max(0, math.ceil(x - .5)), min(width, math.ceil(x2 - .5))
    top, bottom = max(0, math.ceil(y - .5)), min(height, math.ceil(y2 - .5))
    isolated = np.zeros_like(rgba)
    isolated[top:bottom, left:right] = rgba[top:bottom, left:right]
    pad_x = math.ceil(offset[0] / scale) + 1
    pad_y = math.ceil(offset[1] / scale) + 1
    padded = Image.new('RGBa', (width + 2 * pad_x, height + 2 * pad_y))
    padded.paste(Image.fromarray(isolated).convert('RGBa'), (pad_x, pad_y))
    source_box = (
        x - offset[0] / scale + pad_x,
        y - offset[1] / scale + pad_y,
        x + (target_width - offset[0]) / scale + pad_x,
        y + (target_height - offset[1]) / scale + pad_y,
    )
    image = padded.resize(tuple(target_size), Image.Resampling.LANCZOS,
                          box=source_box).convert('RGBA')
    result = np.array(image)
    result[result[..., 3] < 128] = 0
    result[result[..., 3] >= 128, 3] = 255
    return Image.fromarray(result)
