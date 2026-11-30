"""邻格内容不能改变本格；固定画布及输入像素保持不变。"""
import math
from pathlib import Path
import sys
import unittest

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from hachi_sheet_crop import sample_fixed_cell


class FixedCellTest(unittest.TestCase):
    def test_neighbor_independence(self):
        cases = [
            (16, 16, [0, 0, 8, 8], [8, 10], 1, [0, 1]),
            (17, 16, [0, 0, 8.5, 8], [9, 10], 9 / 8.5,
             [0, (10 - 8 * 9 / 8.5) / 2]),
            (16, 16, [8, 8, 16, 16], [8, 10], 1, [0, 1]),
        ]
        for width, height, box, target, scale, offset in cases:
            with self.subTest(box=box):
                x, y, x2, y2 = box
                source = np.zeros((height, width, 4), dtype=np.uint8)
                source[round(y)+2:round(y)+5, round(x)+2:round(x)+5] = [230, 20, 10, 255]
                neighbor = source.copy()
                outside = np.ones((height, width), dtype=bool)
                outside[math.ceil(y-.5):math.ceil(y2-.5),
                        math.ceil(x-.5):math.ceil(x2-.5)] = False
                neighbor[outside] = [10, 230, 20, 255]
                first = sample_fixed_cell(source, box, target, scale, offset)
                second = sample_fixed_cell(neighbor, box, target, scale, offset)
                self.assertTrue(np.array_equal(first, second))
                self.assertEqual(first.size, tuple(target))

    def test_identity_preserves_full_cell(self):
        source = np.arange(4*4*4, dtype=np.uint8).reshape(4, 4, 4)
        source[..., 3] = 255
        result = sample_fixed_cell(source, [0, 0, 4, 4], [4, 4], 1, [0, 0])
        self.assertTrue(np.array_equal(source, result))

    def test_source_is_not_mutated(self):
        source = np.full((12, 12, 4), 255, dtype=np.uint8)
        before = source.copy()
        sample_fixed_cell(source, [0, 0, 6, 6], [8, 8], 1, [1, 1])
        self.assertTrue(np.array_equal(source, before))


if __name__ == '__main__':
    unittest.main()
