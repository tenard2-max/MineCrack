"""블록 대응표(block_map.json) 로딩과 해석 테스트."""

import json
import tempfile
import unittest
from pathlib import Path

from converter.blockmap import (
    AIR_NODE, BlockMap, BlockMapError, MatchKind, ResolvedBlock,
)

DATA_DIR = Path(__file__).resolve().parents[1] / "data"


def load_voxelibre_node_names() -> set:
    """VoxeLibre 0.93 에서 헤드리스 서버로 덤프한 실제 등록 노드 목록."""
    with open(DATA_DIR / "voxelibre_nodes.tsv", encoding="utf-8") as file:
        return {line.split("\t")[0] for line in file if line.strip()}


def load_minecraft_block_names() -> list:
    with open(DATA_DIR / "minecraft_blocks.txt", encoding="utf-8") as file:
        return [line.strip() for line in file if line.strip()]


class BlockMapLoadingTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.block_map = BlockMap.load()

    def test_every_target_node_exists_in_voxelibre(self) -> None:
        """대응표가 내놓을 수 있는 모든 노드가 VoxeLibre 에 실제로 등록되어 있어야 한다."""
        registered = load_voxelibre_node_names()
        missing = sorted(node for node in self.block_map.target_nodes() if node not in registered)
        self.assertEqual(missing, [], f"VoxeLibre 에 없는 대상 노드: {missing[:20]}")

    def test_coverage_is_reasonable(self) -> None:
        names = load_minecraft_block_names()
        coverage = self.block_map.coverage(names)
        exact = coverage["counts"].get(MatchKind.MAPPED, 0) + coverage["counts"].get(MatchKind.AIR, 0)
        self.assertGreater(len(names), 1000)
        self.assertGreater(exact / len(names), 0.60, f"정확 대응 비율이 너무 낮음: {coverage['counts']}")

    def test_most_common_blocks_are_mapped_exactly(self) -> None:
        common = [
            "minecraft:stone", "minecraft:dirt", "minecraft:grass_block", "minecraft:sand", "minecraft:gravel",
            "minecraft:cobblestone", "minecraft:oak_log", "minecraft:oak_leaves", "minecraft:oak_planks",
            "minecraft:water", "minecraft:lava", "minecraft:bedrock", "minecraft:deepslate", "minecraft:coal_ore",
            "minecraft:iron_ore", "minecraft:diamond_ore", "minecraft:white_wool", "minecraft:glass",
            "minecraft:oak_stairs", "minecraft:oak_slab", "minecraft:torch", "minecraft:chest", "minecraft:furnace",
            "minecraft:snow", "minecraft:ice", "minecraft:short_grass", "minecraft:tuff", "minecraft:obsidian",
        ]
        for name in common:
            with self.subTest(name=name):
                _, kind = self.block_map.resolve(name, {})
                self.assertEqual(kind, MatchKind.MAPPED)

    def test_air_variants(self) -> None:
        for name in ("minecraft:air", "minecraft:cave_air", "minecraft:void_air"):
            resolved, kind = self.block_map.resolve(name, {})
            self.assertEqual((resolved.node_name, kind), (AIR_NODE, MatchKind.AIR))

    def test_unknown_block_becomes_stone_and_is_reported_as_default(self) -> None:
        resolved, kind = self.block_map.resolve("minecraft:totally_new_block", {})
        self.assertEqual((resolved.node_name, kind), ("mcl_core:stone", MatchKind.DEFAULT))

    def test_fallback_rule_applies_to_unknown_leaves(self) -> None:
        resolved, kind = self.block_map.resolve("minecraft:future_tree_leaves", {})
        self.assertEqual((resolved.node_name, kind), ("mcl_core:leaves", MatchKind.RULE))

    def test_legacy_alias(self) -> None:
        resolved, kind = self.block_map.resolve("minecraft:grass", {})
        self.assertEqual(resolved.node_name, "mcl_flowers:tallgrass")
        self.assertEqual(kind, MatchKind.MAPPED)


class BlockStateResolutionTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.block_map = BlockMap.load()

    def resolve(self, name: str, **properties: str) -> ResolvedBlock:
        return self.block_map.resolve(name, properties)[0]

    def test_log_axis(self) -> None:
        self.assertEqual(self.resolve("minecraft:oak_log", axis="y"), ResolvedBlock("mcl_core:tree", 0))
        self.assertEqual(self.resolve("minecraft:oak_log", axis="x"), ResolvedBlock("mcl_core:tree", 12))
        self.assertEqual(self.resolve("minecraft:oak_log", axis="z"), ResolvedBlock("mcl_core:tree", 6))

    def test_wood_families_expand(self) -> None:
        self.assertEqual(self.resolve("minecraft:spruce_planks").node_name, "mcl_core:sprucewood")
        self.assertEqual(self.resolve("minecraft:dark_oak_leaves", persistent="false").node_name, "mcl_core:darkleaves")
        self.assertEqual(self.resolve("minecraft:dark_oak_leaves", persistent="true").node_name,
                         "mcl_core:darkleaves_orphan")
        self.assertEqual(self.resolve("minecraft:cherry_log", axis="y").node_name, "mcl_cherry_blossom:cherrytree")
        self.assertEqual(self.resolve("minecraft:crimson_stem", axis="y").node_name, "mcl_crimson:crimson_hyphae")

    def test_color_families_use_voxelibre_names(self) -> None:
        self.assertEqual(self.resolve("minecraft:gray_wool").node_name, "mcl_wool:grey")
        self.assertEqual(self.resolve("minecraft:light_gray_concrete").node_name, "mcl_colorblocks:concrete_silver")
        self.assertEqual(self.resolve("minecraft:lime_stained_glass").node_name, "mcl_core:glass_lime")
        self.assertEqual(self.resolve("minecraft:light_blue_shulker_box").node_name, "mcl_chests:lightblue_shulker_box")

    def test_slab_types(self) -> None:
        self.assertEqual(self.resolve("minecraft:oak_slab", type="bottom"), ResolvedBlock("mcl_stairs:slab_wood", 0))
        self.assertEqual(self.resolve("minecraft:oak_slab", type="top").node_name, "mcl_stairs:slab_wood_top")
        self.assertEqual(self.resolve("minecraft:oak_slab", type="double").node_name, "mcl_stairs:slab_wood_double")
        self.assertEqual(self.resolve("minecraft:cobblestone_slab", type="top").node_name,
                         "mcl_stairs:slab_cobble_top")

    def test_stairs_orientation(self) -> None:
        # 계단 facing 은 "높은 쪽이 향하는 방향". MC 북(-z) = Luanti +Z = facedir 0
        self.assertEqual(self.resolve("minecraft:oak_stairs", facing="north", half="bottom").param2, 0)
        self.assertEqual(self.resolve("minecraft:oak_stairs", facing="east", half="bottom").param2, 1)
        self.assertEqual(self.resolve("minecraft:oak_stairs", facing="south", half="bottom").param2, 2)
        self.assertEqual(self.resolve("minecraft:oak_stairs", facing="west", half="bottom").param2, 3)

    def test_upside_down_stairs_swap_21_and_23(self) -> None:
        self.assertEqual(self.resolve("minecraft:oak_stairs", facing="north", half="top").param2, 20)
        self.assertEqual(self.resolve("minecraft:oak_stairs", facing="east", half="top").param2, 23)
        self.assertEqual(self.resolve("minecraft:oak_stairs", facing="south", half="top").param2, 22)
        self.assertEqual(self.resolve("minecraft:oak_stairs", facing="west", half="top").param2, 21)

    def test_wall_torch_and_floor_torch(self) -> None:
        self.assertEqual(self.resolve("minecraft:torch"), ResolvedBlock("mcl_torches:torch", 1))
        # facing=north 이면 벽은 남쪽(MC +z) = Luanti -Z -> wallmounted 5
        self.assertEqual(self.resolve("minecraft:wall_torch", facing="north"),
                         ResolvedBlock("mcl_torches:torch_wall", 5))
        self.assertEqual(self.resolve("minecraft:wall_torch", facing="east").param2, 3)
        self.assertEqual(self.resolve("minecraft:wall_torch", facing="west").param2, 2)
        self.assertEqual(self.resolve("minecraft:wall_torch", facing="south").param2, 4)

    def test_chest_type_and_facing(self) -> None:
        self.assertEqual(self.resolve("minecraft:chest", type="single", facing="south"),
                         ResolvedBlock("mcl_chests:chest_small", 0))
        self.assertEqual(self.resolve("minecraft:chest", type="left", facing="north").node_name, "mcl_chests:chest_left")
        self.assertEqual(self.resolve("minecraft:chest", type="single", facing="north").param2, 2)

    def test_furnace_lit(self) -> None:
        self.assertEqual(self.resolve("minecraft:furnace", lit="true", facing="west"),
                         ResolvedBlock("mcl_furnaces:furnace_active", 1))
        self.assertEqual(self.resolve("minecraft:furnace", lit="false", facing="west").node_name,
                         "mcl_furnaces:furnace")

    def test_doors_split_into_lower_and_upper(self) -> None:
        self.assertEqual(self.resolve("minecraft:oak_door", half="lower", facing="south").node_name,
                         "mcl_doors:wooden_door_b_1")
        self.assertEqual(self.resolve("minecraft:oak_door", half="upper", facing="south").node_name,
                         "mcl_doors:wooden_door_t_1")

    def test_water_levels(self) -> None:
        self.assertEqual(self.resolve("minecraft:water", level="0"), ResolvedBlock("mcl_core:water_source", 0))
        self.assertEqual(self.resolve("minecraft:water", level="1"), ResolvedBlock("mcl_core:water_flowing", 7))
        self.assertEqual(self.resolve("minecraft:water", level="7"), ResolvedBlock("mcl_core:water_flowing", 1))
        self.assertEqual(self.resolve("minecraft:water", level="8"), ResolvedBlock("mcl_core:water_flowing", 15))
        self.assertEqual(self.resolve("minecraft:lava", level="0").node_name, "mcl_core:lava_source")

    def test_snow_layers_and_crops(self) -> None:
        self.assertEqual(self.resolve("minecraft:snow", layers="1").node_name, "mcl_core:snow")
        self.assertEqual(self.resolve("minecraft:snow", layers="3").node_name, "mcl_core:snow_3")
        self.assertEqual(self.resolve("minecraft:wheat", age="0").node_name, "mcl_farming:wheat_1")
        self.assertEqual(self.resolve("minecraft:wheat", age="7").node_name, "mcl_farming:wheat")
        self.assertEqual(self.resolve("minecraft:farmland", moisture="7").node_name, "mcl_farming:soil_wet")

    def test_double_plant_halves(self) -> None:
        self.assertEqual(self.resolve("minecraft:tall_grass", half="lower").node_name, "mcl_flowers:double_grass")
        self.assertEqual(self.resolve("minecraft:tall_grass", half="upper").node_name, "mcl_flowers:double_grass_top")

    def test_grass_block_snowy(self) -> None:
        self.assertEqual(self.resolve("minecraft:grass_block", snowy="true").node_name,
                         "mcl_core:dirt_with_grass_snow")

    def test_bed_parts(self) -> None:
        self.assertEqual(self.resolve("minecraft:red_bed", part="head", facing="north").node_name,
                         "mcl_beds:bed_red_top")
        self.assertEqual(self.resolve("minecraft:red_bed", part="foot", facing="north").node_name,
                         "mcl_beds:bed_red_bottom")


class BlockMapFormatErrorTest(unittest.TestCase):
    def test_unknown_kind_is_rejected(self) -> None:
        with self.assertRaises(BlockMapError):
            BlockMap({"blocks": {"minecraft:x": {"node": "a:b", "kind": "nope"}}})

    def test_spec_without_node_is_rejected(self) -> None:
        with self.assertRaises(BlockMapError):
            BlockMap({"blocks": {"minecraft:x": {"param2": 3}}})

    def test_bad_json_file_gives_clear_error(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "bad.json"
            path.write_text("{ not json", encoding="utf-8")
            with self.assertRaises(BlockMapError):
                BlockMap.load(path)

    def test_explicit_entry_wins_over_family(self) -> None:
        data = {
            "blocks": {"minecraft:red_wool": "custom:red"},
            "families": [{"variants": [{"mc": "red"}], "patterns": {"minecraft:{mc}_wool": "family:{mc}"}}],
        }
        self.assertEqual(BlockMap(data).resolve("minecraft:red_wool")[0].node_name, "custom:red")

    def test_json_file_is_valid_and_utf8(self) -> None:
        with open(Path(__file__).resolve().parents[1] / "block_map.json", encoding="utf-8") as file:
            self.assertIn("blocks", json.load(file))


if __name__ == "__main__":
    unittest.main()
