"""조명(param1) 계산 테스트. 열 배열의 모양은 (y, z, x)."""

import unittest

import numpy as np

from converter.lighting import (
    LIGHTING_COLUMN_COMPUTED, NodeLight, NodeLightTable, compute_column_param1, spread_light,
)

AIR, STONE, TORCH, GLASS, LEAVES, LAVA = 0, 1, 2, 3, 4, 5
NAMES = {AIR: "air", STONE: "stone", TORCH: "torch", GLASS: "glass", LEAVES: "leaves", LAVA: "lava"}
TABLE = NodeLightTable({
    "stone": NodeLight(False, False, 0),
    "torch": NodeLight(True, True, 14),
    "glass": NodeLight(True, True, 0),
    "leaves": NodeLight(True, False, 0),     # 빛은 퍼지지만 직접 햇빛은 막는다
    "lava": NodeLight(False, False, 14),     # 불투명한 광원
})


def empty_column(height: int = 32) -> np.ndarray:
    return np.zeros((height, 16, 16), dtype=np.uint16)


def day(param1: np.ndarray) -> np.ndarray:
    return param1 & 0x0F


def night(param1: np.ndarray) -> np.ndarray:
    return param1 >> 4


class SunlightTest(unittest.TestCase):
    def test_open_sky_is_fully_lit_by_day_only(self) -> None:
        light = compute_column_param1(empty_column(), NAMES, TABLE)
        self.assertTrue((day(light) == 15).all())
        self.assertTrue((night(light) == 0).all())

    def test_sunlight_stops_below_a_solid_node_but_not_around_it(self) -> None:
        column = empty_column()
        column[20, 8, 8] = STONE
        light = compute_column_param1(column, NAMES, TABLE)
        self.assertEqual(day(light)[21, 8, 8], 15)        # 위: 직사광
        self.assertEqual(day(light)[19, 8, 8], 14)        # 바로 아래: 옆에서 퍼진 빛 (15 - 1)
        self.assertEqual(day(light)[10, 8, 8], 14)        # 돌 바로 밑 그늘 전체: 옆 칸(직사광 15)에서 퍼진 14
        self.assertEqual(day(light)[10, 8, 9], 15)        # 옆 칸은 직사광

    def test_sealed_cave_is_dark(self) -> None:
        column = np.full((32, 16, 16), STONE, dtype=np.uint16)
        column[5:8, 4:8, 4:8] = AIR
        light = compute_column_param1(column, NAMES, TABLE)
        self.assertTrue((light == 0).all())

    def test_cave_entrance_gradient(self) -> None:
        # 지표면(y=20 이상은 공기) 아래 터널: x=0 에서 열려 있고 x 방향으로 뻗어 있음
        column = np.full((32, 16, 16), STONE, dtype=np.uint16)
        column[20:, :, :] = AIR
        column[10:12, 8, 0:12] = AIR       # 터널
        column[12:20, 8, 0] = AIR          # 수직 구멍(입구) -> 터널에 직사광이 들어옴
        light = day(compute_column_param1(column, NAMES, TABLE))
        self.assertEqual(light[19, 8, 0], 15)
        self.assertEqual(light[11, 8, 0], 15)                         # 구멍 바로 아래: 직사광이 그대로 내려옴
        self.assertEqual(light[11, 8, 1], 14)
        self.assertEqual(light[11, 8, 5], 10)
        self.assertEqual(light[11, 8, 11], 4)

    def test_leaves_block_direct_sun_but_pass_spread_light(self) -> None:
        column = empty_column()
        column[20, :, :] = LEAVES          # 열 전체를 덮는 잎 층
        light = day(compute_column_param1(column, NAMES, TABLE))
        self.assertEqual(light[21, 0, 0], 15)
        # 잎 층 자체는 위(15)에서 퍼진 14 를 받고, 그 아래로는 계속 1 씩 줄며 퍼진다 (직사광은 아님)
        self.assertEqual(light[20, 0, 0], 14)
        self.assertEqual(light[19, 0, 0], 13)
        self.assertEqual(light[10, 0, 0], 4)

    def test_glass_lets_sunlight_through(self) -> None:
        column = empty_column()
        column[20, :, :] = GLASS
        light = day(compute_column_param1(column, NAMES, TABLE))
        self.assertEqual(light[10, 5, 5], 15)


class ArtificialLightTest(unittest.TestCase):
    def test_torch_in_sealed_room_lights_both_banks_and_decays(self) -> None:
        column = np.full((32, 16, 16), STONE, dtype=np.uint16)
        column[5:8, 2:14, 2:14] = AIR
        column[6, 8, 8] = TORCH
        light = compute_column_param1(column, NAMES, TABLE)
        self.assertEqual(day(light)[6, 8, 8], 14)
        self.assertEqual(night(light)[6, 8, 8], 14)
        self.assertEqual(day(light)[6, 8, 9], 13)
        self.assertEqual(day(light)[6, 8, 12], 10)
        self.assertEqual(day(light)[6, 8, 11], night(light)[6, 8, 11])
        self.assertEqual(light[0, 0, 0], 0)  # 방 밖(돌 속)은 0

    def test_opaque_light_source_keeps_its_own_light_and_lights_neighbors(self) -> None:
        column = np.full((32, 16, 16), STONE, dtype=np.uint16)
        column[5:8, 2:14, 2:14] = AIR
        column[5, 8, 8] = LAVA
        light = day(compute_column_param1(column, NAMES, TABLE))
        self.assertEqual(light[5, 8, 8], 14)
        self.assertEqual(light[6, 8, 8], 13)

    def test_torch_light_adds_to_sunlight_by_maximum_not_sum(self) -> None:
        column = empty_column()
        column[10, 8, 8] = TORCH
        light = compute_column_param1(column, NAMES, TABLE)
        self.assertEqual(day(light)[10, 8, 8], 15)
        self.assertEqual(night(light)[10, 8, 8], 14)
        self.assertEqual(night(light)[10, 8, 9], 13)

    def test_light_never_enters_opaque_nodes(self) -> None:
        column = np.full((32, 16, 16), STONE, dtype=np.uint16)
        column[6, 8, 8] = TORCH
        light = compute_column_param1(column, NAMES, TABLE)
        self.assertEqual(light[6, 8, 9], 0)


class SpreadTest(unittest.TestCase):
    def test_spread_stops_at_walls_and_converges(self) -> None:
        light = np.zeros((1, 1, 20), dtype=np.uint8)
        light[0, 0, 0] = 15
        passable = np.ones((1, 1, 20), dtype=bool)
        passable[0, 0, 5] = False
        result = spread_light(light, passable, np.zeros_like(passable))
        self.assertEqual(list(result[0, 0, :6]), [15, 14, 13, 12, 11, 0])
        self.assertEqual(int(result[0, 0, 10]), 0)

    def test_lighting_complete_constant_has_vertical_bits_only(self) -> None:
        self.assertEqual(LIGHTING_COLUMN_COMPUTED, 0xF492)


class NodeLightTableTest(unittest.TestCase):
    def test_load_real_voxelibre_table(self) -> None:
        table = NodeLightTable.load()
        self.assertEqual(table.get("air"), NodeLight(True, True, 0))
        self.assertFalse(table.get("mcl_core:stone").light_propagates)
        self.assertTrue(table.get("mcl_core:glass").sunlight_propagates)
        self.assertEqual(table.get("mcl_torches:torch").light_source, 14)
        self.assertEqual(table.get("mcl_core:lava_source").light_source, 14)
        self.assertTrue(table.get("mcl_core:leaves").light_propagates)
        self.assertFalse(table.get("mcl_core:leaves").sunlight_propagates)

    def test_unknown_node_is_opaque(self) -> None:
        self.assertFalse(NodeLightTable({}).get("nope:nope").light_propagates)


if __name__ == "__main__":
    unittest.main()
