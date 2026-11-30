"""鼓腮方向政策回归：左右弧向、无法判定及腮红误识别。"""
import sys
import unittest
import re
import copy
from unittest.mock import patch
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/'tools'))
import hachi_cheeks as C
import hachi_face_check as F


class CheekPolicyTest(unittest.TestCase):
    def test_centroid_direction_and_reversed_direction(self):
        mask = np.asarray([[1, 0, 0], [0, 1, 0], [0, 0, 1],
                           [0, 1, 0], [1, 0, 0]], dtype=bool)
        self.assertEqual(C.curvature(mask)['direction'], ')')
        self.assertEqual(C.curvature(mask[:, ::-1])['direction'], '(')

    def test_straight_line_is_not_accepted_as_a_curve(self):
        self.assertEqual(C.curvature(np.ones((7, 1), dtype=bool))['direction'], '无法判定')

    def test_brackets_above_a_short_central_omega_are_still_measured(self):
        p = ROOT/'tests/fixtures/hachi_cheeks/hachiware_hanbok_hold_4.png'
        original = C.check(p, required=True)
        self.assertTrue(original['passed'])
        geometry = copy.deepcopy(F.extract(p, reference=True, allow_blink=True))
        cheek_top = max(v['bbox'][1] for v in original['sides'].values())
        # 角色原图不变，仅模拟中央ω较短时的已检测嘴框。
        mouth = geometry['geometry']['mouth']
        mouth[1] = cheek_top + 4
        mouth[3] = max(mouth[3], mouth[1] + 3)
        with patch.object(C.F, 'extract', return_value=geometry):
            result = C.check(p, required=True)
        self.assertTrue(result['passed'], result['reasons'])
        self.assertEqual({k: v['direction'] for k, v in result['sides'].items()},
                         {'left': ')', 'right': '('})

    def test_delivered_correct_chewing_frames(self):
        # 韩服 11-18 起游戏里不用四肢动作帧，帧图留在测试夹具里继续做鼓腮回归样本。
        for outfit in ('hanbok', 'chatsumi'):
            for k in (4, 5, 6, 7):
                with self.subTest(outfit=outfit, frame=k):
                    base = ROOT/'tests/fixtures/hachi_cheeks' if outfit == 'hanbok' else ROOT/'assets/anim/outfit'
                    p = base/f'hachiware_{outfit}_hold_{k}.png'
                    self.assertTrue(C.check(p, required=True)['passed'])

    def test_open_mouth_blush_strokes_are_not_cheeks(self):
        for outfit, clip in (('chatsumi', 'walk'), ('dongpo', 'run')):
            for k in range(1, 9):
                with self.subTest(outfit=outfit, frame=k):
                    p = ROOT/f'assets/anim/outfit/hachiware_{outfit}_{clip}_{k}.png'
                    r = C.check(p)
                    self.assertTrue(r['passed'])
                    self.assertFalse(r['sides'])

    def test_food_raises_only_for_open_mouth_frames(self):
        registry = (ROOT/'food_hands.lua').read_text()
        for outfit in ('ghost', 'chatsumi'):
            block = re.search('    hachiware_'+outfit+r' = \{\n(.*?)\n    \},', registry, re.S)[1]
            rows = block.splitlines()
            self.assertEqual(len(rows), 8)
            for k, row in enumerate(rows, 1):
                with self.subTest(outfit=outfit, frame=k):
                    p = ROOT/f'assets/anim/outfit/hachiware_{outfit}_hold_{k}.png'
                    opened = F.extract(p, reference=True, allow_blink=True)['expression'] == 'open'
                    self.assertEqual('mouth=' in row, opened)


if __name__ == '__main__':
    unittest.main()
