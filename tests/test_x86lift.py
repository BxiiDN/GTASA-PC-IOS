import json, pathlib, subprocess, sys, tempfile, unittest
ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools" / "x86lift"))
import x86lift


class LifterTests(unittest.TestCase):
    def test_generated_code_is_reproducible(self):
        for mod in ("neondrift", "semantics"):
            with tempfile.TemporaryDirectory() as t:
                pe = x86lift.PE((ROOT / "fixtures" / mod / f"{mod}.dll").read_bytes())
                rep = x86lift.Lifter(pe, mod).run(pathlib.Path(t), None)
                self.assertTrue(rep["fully_translated"], rep["unsupported"])
                for suffix in ("_code.c", "_data.c", "_exports.h"):
                    self.assertEqual((pathlib.Path(t) / f"{mod}{suffix}").read_text(),
                                     (ROOT / "generated" / mod / f"{mod}{suffix}").read_text(),
                                     f"generated/{mod}{suffix} is stale; re-run x86lift")

    def test_executable_sections_are_not_emitted_as_data(self):
        data = (ROOT / "generated" / "neondrift" / "neondrift_data.c").read_text()
        self.assertNotIn(".text", data)

    def test_rejects_non_i386(self):
        raw = bytearray(512); raw[:2] = b"MZ"; raw[0x3C] = 0x40; raw[0x40:0x44] = b"PE\0\0"
        raw[0x44:0x46] = (0x8664).to_bytes(2, "little")
        with self.assertRaises(ValueError):
            x86lift.PE(bytes(raw))

    def test_survey_reports_unsupported_instead_of_success(self):
        pe = x86lift.PE((ROOT / "fixtures" / "neondrift" / "neondrift.dll").read_bytes())
        s = x86lift.Lifter(pe, "nd").survey()
        self.assertEqual(s["coverage_percent"], 100.0)
        lifter = x86lift.Lifter(pe, "nd")
        import capstone
        md = capstone.Cs(capstone.CS_ARCH_X86, capstone.CS_MODE_32); md.detail = True
        fld = next(md.disasm(bytes.fromhex("d905 00104000"), 0x1000))  # fld dword ptr [0x401000]
        with self.assertRaises(x86lift.Unsupported):
            lifter.lift_insn(fld, 0)


if __name__ == "__main__":
    unittest.main()
