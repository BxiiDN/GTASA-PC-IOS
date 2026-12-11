#!/usr/bin/env python3
"""x86lift — ahead-of-time translator from 32-bit x86 PE code to portable C.

The output is compiled by Apple clang for arm64-apple-ios and statically linked
into the app. Nothing here runs on the device: there is no interpreter, no JIT
and no loader for executable guest code. Only non-executable PE sections are
emitted as data; .text is translated, never copied.

Scope (honest): integer x86-32 subset produced by modern compilers for the
fixture (mov/alu/shift/mul/div/setcc/cmovcc/jcc/call/ret/push/pop/lea/rep
stos/movs). x87, SSE, SEH via fs:, indirect branches without a build-time
target table, and self-modifying code are reported as unsupported and
translated to an explicit runtime fault, never to a silent success.

Usage:
  x86lift.py <in.dll|in.exe> --name <module> --out <dir> [--report <json>]
"""
from __future__ import annotations

import argparse
import hashlib
import json
import struct
import sys
from pathlib import Path

try:
    import capstone
    from capstone import x86 as cx
except ImportError:  # pragma: no cover
    sys.exit("x86lift needs capstone: pip install capstone")

IMAGE_SCN_MEM_EXECUTE = 0x20000000
IMAGE_SCN_CNT_CODE = 0x00000020


# --------------------------------------------------------------------------- PE
class PE:
    def __init__(self, data: bytes):
        self.data = data
        if data[:2] != b"MZ":
            raise ValueError("not an MZ file")
        pe = struct.unpack_from("<I", data, 0x3C)[0]
        if data[pe:pe + 4] != b"PE\0\0":
            raise ValueError("missing PE signature")
        machine, nsec, _, _, _, optsz, chars = struct.unpack_from("<HHIIIHH", data, pe + 4)
        if machine != 0x14C:
            raise ValueError(f"only i386 PE is supported by this lifter (machine 0x{machine:x})")
        opt = pe + 24
        if struct.unpack_from("<H", data, opt)[0] != 0x10B:
            raise ValueError("expected PE32 optional header")
        self.entry_rva = struct.unpack_from("<I", data, opt + 16)[0]
        self.image_base = struct.unpack_from("<I", data, opt + 28)[0]
        self.image_size = struct.unpack_from("<I", data, opt + 56)[0]
        ndirs = struct.unpack_from("<I", data, opt + 92)[0]
        self.dirs = [struct.unpack_from("<II", data, opt + 96 + 8 * i) for i in range(ndirs)]
        self.is_dll = bool(chars & 0x2000)
        self.sections = []
        so = opt + optsz
        for i in range(nsec):
            name = data[so + 40 * i: so + 40 * i + 8].rstrip(b"\0").decode("latin-1")
            vsize, va, rawsz, rawptr = struct.unpack_from("<IIII", data, so + 40 * i + 8)
            ch = struct.unpack_from("<I", data, so + 40 * i + 36)[0]
            self.sections.append(dict(name=name, va=va, vsize=vsize, rawsz=rawsz, rawptr=rawptr, chars=ch))
        self.image = bytearray(max(self.image_size, 1))
        for s in self.sections:
            n = min(s["rawsz"], s["vsize"] or s["rawsz"])
            self.image[s["va"]: s["va"] + n] = data[s["rawptr"]: s["rawptr"] + n]

    def is_exec(self, rva: int) -> bool:
        for s in self.sections:
            if s["va"] <= rva < s["va"] + max(s["vsize"], s["rawsz"]):
                return bool(s["chars"] & (IMAGE_SCN_MEM_EXECUTE | IMAGE_SCN_CNT_CODE))
        return False

    def cstr(self, rva: int) -> str:
        end = self.image.index(0, rva)
        return self.image[rva:end].decode("latin-1")

    def exports(self) -> dict[str, int]:
        if not self.dirs or self.dirs[0][0] == 0:
            return {}
        rva = self.dirs[0][0]
        (_, _, _, _, _, _, nfun, nnames, afun, anames, aord) = struct.unpack_from("<IIHHIIIIIII", self.image, rva)
        out = {}
        for i in range(nnames):
            nrva = struct.unpack_from("<I", self.image, anames + 4 * i)[0]
            ordi = struct.unpack_from("<H", self.image, aord + 2 * i)[0]
            frva = struct.unpack_from("<I", self.image, afun + 4 * ordi)[0]
            out[self.cstr(nrva)] = frva
        return out

    def imports(self) -> list[str]:
        if len(self.dirs) < 2 or self.dirs[1][0] == 0:
            return []
        out, rva = [], self.dirs[1][0]
        while True:
            ilt, _, _, name, iat = struct.unpack_from("<IIIII", self.image, rva)
            if name == 0:
                break
            out.append(self.cstr(name))
            rva += 20
        return out


# ------------------------------------------------------------------ lifter core
REG32 = ["eax", "ecx", "edx", "ebx", "esp", "ebp", "esi", "edi"]
REG16 = {"ax": "eax", "cx": "ecx", "dx": "edx", "bx": "ebx", "sp": "esp", "bp": "ebp", "si": "esi", "di": "edi"}
REG8L = {"al": "eax", "cl": "ecx", "dl": "edx", "bl": "ebx"}
REG8H = {"ah": "eax", "ch": "ecx", "dh": "edx", "bh": "ebx"}
MASK = {1: "0xFFu", 2: "0xFFFFu", 4: "0xFFFFFFFFu"}
SIGN = {1: "0x80u", 2: "0x8000u", 4: "0x80000000u"}
CC = {
    "o": "of", "no": "!of", "b": "cf", "ae": "!cf", "e": "zf", "ne": "!zf",
    "be": "cf|zf", "a": "!(cf|zf)", "s": "sf", "ns": "!sf", "p": "pf", "np": "!pf",
    "l": "sf!=of", "ge": "sf==of", "le": "zf|(sf!=of)", "g": "!zf&&(sf==of)",
}


class Unsupported(Exception):
    pass


class Lifter:
    def __init__(self, pe: PE, name: str):
        self.pe = pe
        self.name = name
        self.base = pe.image_base
        self.md = capstone.Cs(capstone.CS_ARCH_X86, capstone.CS_MODE_32)
        self.md.detail = True
        self.functions: dict[int, dict] = {}
        self.unsupported: dict[str, int] = {}
        self.mnemonics: dict[str, int] = {}

    # ---- discovery
    def decode(self, va: int):
        rva = va - self.base
        if not self.pe.is_exec(rva):
            raise Unsupported(f"control flow into non-executable rva 0x{rva:x}")
        insn = next(self.md.disasm(bytes(self.pe.image[rva: rva + 16]), va, 1), None)
        if insn is None:
            raise Unsupported(f"undecodable bytes at 0x{va:x}")
        return insn

    def discover(self, roots: list[int]):
        pending = list(roots)
        entries = set(roots)
        while pending:
            entry = pending.pop()
            if entry in self.functions:
                continue
            insns, work, targets = {}, [entry], set()
            while work:
                va = work.pop()
                while va not in insns:
                    ins = self.decode(va)
                    insns[va] = ins
                    m = ins.mnemonic
                    nxt = va + ins.size
                    op0 = ins.operands[0] if ins.operands else None
                    if m == "call":
                        if op0 is not None and op0.type == cx.X86_OP_IMM:
                            if op0.imm not in entries:
                                entries.add(op0.imm)
                                pending.append(op0.imm)
                        va = nxt
                        continue
                    if m.startswith("ret"):
                        break
                    if m == "jmp":
                        if op0.type == cx.X86_OP_IMM:
                            if op0.imm in entries and op0.imm != entry:
                                break  # tail call
                            targets.add(op0.imm)
                            va = op0.imm
                            continue
                        break  # indirect jmp: lifted as fault
                    if m.startswith("j") or m in ("loop", "jecxz"):
                        targets.add(op0.imm)
                        work.append(op0.imm)
                    if m in ("int3", "ud2", "hlt"):
                        break
                    va = nxt
            self.functions[entry] = dict(insns=insns, targets=targets)
        # a jmp discovered before its target became an entry must become a tail call
        self.entries = set(self.functions)

    # ---- operand helpers
    def reg_read(self, r: str) -> str:
        if r in REG32:
            return r
        if r in REG16:
            return f"({REG16[r]} & 0xFFFFu)"
        if r in REG8L:
            return f"({REG8L[r]} & 0xFFu)"
        if r in REG8H:
            return f"(({REG8H[r]} >> 8) & 0xFFu)"
        raise Unsupported(f"register {r}")

    def reg_write(self, r: str, v: str) -> str:
        if r in REG32:
            return f"{r} = (uint32_t)({v});"
        if r in REG16:
            b = REG16[r]
            return f"{b} = ({b} & 0xFFFF0000u) | ((uint32_t)({v}) & 0xFFFFu);"
        if r in REG8L:
            b = REG8L[r]
            return f"{b} = ({b} & 0xFFFFFF00u) | ((uint32_t)({v}) & 0xFFu);"
        if r in REG8H:
            b = REG8H[r]
            return f"{b} = ({b} & 0xFFFF00FFu) | (((uint32_t)({v}) & 0xFFu) << 8);"
        raise Unsupported(f"register {r}")

    def addr(self, ins, op) -> str:
        mem = op.mem
        if mem.segment != 0:
            raise Unsupported(f"segment override {ins.reg_name(mem.segment)} (TLS/SEH)")
        parts = []
        if mem.base != 0:
            parts.append(self.reg_read(ins.reg_name(mem.base)))
        if mem.index != 0:
            idx = self.reg_read(ins.reg_name(mem.index))
            parts.append(f"{idx}*{mem.scale}u" if mem.scale != 1 else idx)
        if mem.disp or not parts:
            parts.append(f"0x{mem.disp & 0xFFFFFFFF:X}u")
        return "(uint32_t)(" + " + ".join(parts) + ")"

    def read(self, ins, op) -> str:
        if op.type == cx.X86_OP_REG:
            return self.reg_read(ins.reg_name(op.reg))
        if op.type == cx.X86_OP_IMM:
            return f"0x{op.imm & ((1 << (8 * op.size)) - 1):X}u"
        if op.type == cx.X86_OP_MEM:
            return f"RX_LD{8 * op.size}({self.addr(ins, op)})"
        raise Unsupported("operand type")

    def write(self, ins, op, v: str) -> str:
        if op.type == cx.X86_OP_REG:
            return self.reg_write(ins.reg_name(op.reg), v)
        if op.type == cx.X86_OP_MEM:
            return f"RX_ST{8 * op.size}({self.addr(ins, op)}, {v});"
        raise Unsupported("write to immediate")

    # ---- flags
    @staticmethod
    def szp(res: str, sz: int) -> list[str]:
        return [f"zf = (({res}) & {MASK[sz]}) == 0;", f"sf = (({res}) & {SIGN[sz]}) != 0;",
                f"pf = rx_parity((uint8_t)({res}));"]

    def alu(self, ins, kind: str) -> list[str]:
        d, s = ins.operands[0], ins.operands[1]
        sz = d.size
        a, b = self.read(ins, d), self.read(ins, s)
        if s.size != sz and s.type == cx.X86_OP_IMM:
            b = f"({b} & {MASK[sz]})"
        L = [f"a = {a}; b = {b} & {MASK[sz]};"]
        if kind in ("add", "adc"):
            carry = " + (uint64_t)cf" if kind == "adc" else ""
            L.append(f"w = (uint64_t)a + b{carry}; r = (uint32_t)w & {MASK[sz]};")
            L.append(f"cf = (w >> {8 * sz}) & 1; of = (((a ^ r) & (b ^ r)) & {SIGN[sz]}) != 0;")
        elif kind in ("sub", "sbb", "cmp"):
            borrow = " - (uint64_t)cf" if kind == "sbb" else ""
            L.append(f"w = (uint64_t)a - b{borrow}; r = (uint32_t)w & {MASK[sz]};")
            L.append(f"cf = (w >> 63) & 1; of = (((a ^ b) & (a ^ r)) & {SIGN[sz]}) != 0;")
        elif kind in ("and", "test"):
            L.append(f"r = a & b; cf = 0; of = 0;")
        elif kind == "or":
            L.append(f"r = a | b; cf = 0; of = 0;")
        elif kind == "xor":
            L.append(f"r = a ^ b; cf = 0; of = 0;")
        L += self.szp("r", sz)
        if kind not in ("cmp", "test"):
            L.append(self.write(ins, d, "r"))
        return L

    def shift(self, ins, kind: str) -> list[str]:
        d = ins.operands[0]
        sz = d.size
        bits = 8 * sz
        cnt = self.read(ins, ins.operands[1]) if len(ins.operands) > 1 else "1u"
        L = [f"n = ({cnt}) & 31u; a = {self.read(ins, d)};", "if (n) {"]
        if kind == "shl":
            L.append(f"  r = (uint32_t)(((uint64_t)a << n) & {MASK[sz]}); cf = n <= {bits} ? ((a >> ({bits} - n)) & 1) : 0;"
                     f" of = ((r & {SIGN[sz]}) != 0) ^ cf;")
        elif kind == "shr":
            L.append(f"  r = (uint32_t)((uint64_t)a >> n); cf = (a >> (n - 1)) & 1; of = (a & {SIGN[sz]}) != 0;")
        elif kind == "sar":
            L.append(f"  { {1: 'int8_t', 2: 'int16_t', 4: 'int32_t'}[sz] } sa = ({ {1: 'int8_t', 2: 'int16_t', 4: 'int32_t'}[sz] })a;"
                     f" r = (uint32_t)(sa >> (n > {bits - 1} ? {bits - 1} : n)) & {MASK[sz]};"
                     f" cf = (uint32_t)(sa >> (n - 1 > {bits - 1} ? {bits - 1} : n - 1)) & 1; of = 0;")
        elif kind in ("rol", "ror"):
            L.append(f"  n %= {bits}u; r = n ? (uint32_t)(" +
                     (f"((a << n) | (a >> ({bits} - n)))" if kind == "rol" else f"((a >> n) | (a << ({bits} - n)))") +
                     f" & {MASK[sz]}) : a;")
            L.append(f"  cf = " + ("r & 1;" if kind == "rol" else f"(r & {SIGN[sz]}) != 0;"))
            L.append("  " + self.write(ins, d, "r") + " }")
            return L
        L += ["  " + x for x in self.szp("r", sz)]
        L.append("  " + self.write(ins, d, "r"))
        L.append("}")
        return L

    def sx(self, v: str, sz: int) -> str:
        t = {1: "int8_t", 2: "int16_t", 4: "int32_t"}[sz]
        return f"(uint32_t)(int32_t)({t})({v})"

    def push(self, v: str) -> list[str]:
        return [f"t = {v};", "esp -= 4;", "RX_ST32(esp, t);"]

    def call(self, target: int) -> list[str]:
        if target not in self.entries and not getattr(self, "surveying", False):
            raise Unsupported(f"call to undiscovered 0x{target:x}")
        return ["RX_SAVE();", f"rx_fn_{target:08x}(c);", "RX_LOAD();"]

    # ---- one instruction
    def lift_insn(self, ins, fn) -> list[str]:
        m = ins.mnemonic
        ops = ins.operands
        prefix = ins.prefix[0] if ins.prefix else 0
        self.mnemonics[m] = self.mnemonics.get(m, 0) + 1
        nxt = ins.address + ins.size
        if m == "nop" or m == "endbr32":
            return []
        if m == "mov":
            return [self.write(ins, ops[0], self.read(ins, ops[1]))]
        if m == "movzx":
            return [self.write(ins, ops[0], self.read(ins, ops[1]))]
        if m == "movsx":
            return [self.write(ins, ops[0], f"({self.sx(self.read(ins, ops[1]), ops[1].size)} & {MASK[ops[0].size]})")]
        if m == "lea":
            return [self.write(ins, ops[0], self.addr(ins, ops[1]))]
        if m in ("add", "adc", "sub", "sbb", "cmp", "and", "or", "xor", "test"):
            return self.alu(ins, m)
        if m in ("inc", "dec"):
            sz = ops[0].size
            op = "+" if m == "inc" else "-"
            L = [f"a = {self.read(ins, ops[0])}; r = (a {op} 1u) & {MASK[sz]};"]
            L.append(f"of = r == {SIGN[sz] if m == 'inc' else '(' + SIGN[sz] + ' - 1u)'};")
            return L + self.szp("r", sz) + [self.write(ins, ops[0], "r")]
        if m == "neg":
            sz = ops[0].size
            L = [f"a = {self.read(ins, ops[0])}; r = (0u - a) & {MASK[sz]}; cf = a != 0; of = a == {SIGN[sz]};"]
            return L + self.szp("r", sz) + [self.write(ins, ops[0], "r")]
        if m == "not":
            return [self.write(ins, ops[0], f"(~{self.read(ins, ops[0])}) & {MASK[ops[0].size]}")]
        if m in ("shl", "sal", "shr", "sar", "rol", "ror"):
            return self.shift(ins, "shl" if m == "sal" else m)
        if m in ("shld", "shrd"):
            if ops[0].size != 4:
                raise Unsupported(f"{m} 16-bit")
            d, s, k = (self.read(ins, o) for o in ops)
            if m == "shld":
                calc = "r = (a << n) | (b >> (32u - n)); cf = (a >> (32u - n)) & 1;"
            else:
                calc = "r = (a >> n) | (b << (32u - n)); cf = (a >> (n - 1u)) & 1;"
            return [f"n = ({k}) & 31u; a = {d}; b = {s};",
                    f"if (n) {{ {calc} of = ((r ^ a) & 0x80000000u) != 0;",
                    "  " + " ".join(self.szp("r", 4)), "  " + self.write(ins, ops[0], "r") + " }"]
        if m == "imul":
            if len(ops) == 1:
                if ops[0].size != 4:
                    raise Unsupported("imul r/m8/16")
                return [f"sw = (int64_t)(int32_t)eax * (int32_t){self.read(ins, ops[0])};",
                        "eax = (uint32_t)sw; edx = (uint32_t)((uint64_t)sw >> 32);",
                        "cf = of = (sw != (int64_t)(int32_t)eax);"]
            src = self.read(ins, ops[1])
            mul = self.read(ins, ops[2]) if len(ops) == 3 else self.read(ins, ops[0])
            if ops[0].size != 4:
                raise Unsupported("imul 16-bit")
            return [f"sw = (int64_t)(int32_t){src} * (int32_t){mul};",
                    "cf = of = (sw != (int64_t)(int32_t)sw);",
                    self.write(ins, ops[0], "(uint32_t)sw")]
        if m == "mul":
            if ops[0].size != 4:
                raise Unsupported("mul r/m8/16")
            return [f"w = (uint64_t)eax * {self.read(ins, ops[0])};",
                    "eax = (uint32_t)w; edx = (uint32_t)(w >> 32); cf = of = edx != 0;"]
        if m in ("div", "idiv"):
            if ops[0].size != 4:
                raise Unsupported(f"{m} r/m8/16")
            d = self.read(ins, ops[0])
            if m == "div":
                return [f"b = {d}; if (!b) RX_FAULT(0x{ins.address:x}u, \"divide by zero\");",
                        "w = ((uint64_t)edx << 32) | eax; if (w / b > 0xFFFFFFFFull) RX_FAULT(0x%xu, \"divide overflow\");" % ins.address,
                        "eax = (uint32_t)(w / b); edx = (uint32_t)(w % b);"]
            return [f"b = {d}; if (!b) RX_FAULT(0x{ins.address:x}u, \"divide by zero\");",
                    "sw = (int64_t)(((uint64_t)edx << 32) | eax);",
                    "{ int64_t q = sw / (int32_t)b; if (q > INT32_MAX || q < INT32_MIN) RX_FAULT(0x%xu, \"divide overflow\");" % ins.address,
                    "  eax = (uint32_t)(int32_t)q; edx = (uint32_t)(int32_t)(sw % (int32_t)b); }"]
        if m == "cdq":
            return ["edx = (eax & 0x80000000u) ? 0xFFFFFFFFu : 0u;"]
        if m == "cwde":
            return [f"eax = {self.sx('eax & 0xFFFFu', 2)};"]
        if m == "push":
            return self.push(self.read(ins, ops[0]) if ops[0].type != cx.X86_OP_IMM else f"0x{ops[0].imm & 0xFFFFFFFF:X}u")
        if m == "pop":
            return ["t = RX_LD32(esp); esp += 4;", self.write(ins, ops[0], "t")]
        if m == "leave":
            return ["esp = ebp; ebp = RX_LD32(esp); esp += 4;"]
        if m == "xchg":
            return [f"t = {self.read(ins, ops[0])};", self.write(ins, ops[0], self.read(ins, ops[1])),
                    self.write(ins, ops[1], "t")]
        if m.startswith("set"):
            return [self.write(ins, ops[0], f"({CC[m[3:]]}) ? 1u : 0u")]
        if m.startswith("cmov"):
            return [f"if ({CC[m[4:]]}) {{ {self.write(ins, ops[0], self.read(ins, ops[1]))} }}"]
        if m in ("stosb", "stosw", "stosd", "movsb", "movsw", "movsd"):
            sz = {"b": 1, "w": 2, "d": 4}[m[-1]]
            body = (f"RX_ST{8 * sz}(edi, eax & {MASK[sz]}); edi += {sz};" if m.startswith("stos")
                    else f"RX_ST{8 * sz}(edi, RX_LD{8 * sz}(esi)); esi += {sz}; edi += {sz};")
            if prefix in (0xF3,):
                return [f"while (ecx) {{ {body} ecx--; }}"]
            if prefix:
                raise Unsupported(f"{m} with prefix 0x{prefix:x}")
            return [body]
        if m == "call":
            if ops[0].type != cx.X86_OP_IMM:
                return [f"RX_FAULT(0x{ins.address:x}u, \"indirect call without build-time target table\");"]
            return self.push(f"0x{nxt:X}u") + self.call(ops[0].imm)
        if m.startswith("ret"):
            pop = ops[0].imm if ops else 0
            return [f"esp += {4 + pop};", "RX_SAVE();", "return;"]
        if m == "jmp":
            if ops[0].type != cx.X86_OP_IMM:
                return [f"RX_FAULT(0x{ins.address:x}u, \"indirect jump without build-time target table\");"]
            tgt = ops[0].imm
            if tgt in self.entries and tgt != fn:
                return self.call(tgt) + ["return;"]
            return [f"goto L_{tgt:x};"]
        if m.startswith("j") and m[1:] in CC:
            return [f"if ({CC[m[1:]]}) goto L_{ops[0].imm:x};"]
        if m in ("int3", "ud2", "hlt"):
            return [f"RX_FAULT(0x{ins.address:x}u, \"{m}\");"]
        raise Unsupported(m)

    # ---- function emission
    def emit_function(self, entry: int) -> str:
        f = self.functions[entry]
        insns = f["insns"]
        labels = set(f["targets"])
        out = [f"void rx_fn_{entry:08x}(RxCtx *c) {{", "  RX_LOCALS();", "  RX_LOAD();"]
        order = sorted(insns)
        for i, va in enumerate(order):
            ins = insns[va]
            if va in labels:
                out.append(f"L_{va:x}: ;")
            try:
                body = self.lift_insn(ins, entry)
            except Unsupported as e:
                self.unsupported[str(e)] = self.unsupported.get(str(e), 0) + 1
                body = [f"RX_FAULT(0x{va:x}u, \"unsupported: {str(e).replace(chr(34), '')}\");"]
            out.append(f"  /* {va:08x}: {ins.mnemonic} {ins.op_str} */")
            out += ["  " + b for b in body]
            # linear fallthrough into a block that is not adjacent must be explicit
            nxt = va + ins.size
            m = ins.mnemonic
            terminal = m.startswith("ret") or m == "jmp" or m in ("int3", "ud2", "hlt")
            if not terminal:
                if i + 1 < len(order) and order[i + 1] == nxt:
                    continue
                if nxt in insns:
                    out.append(f"  goto L_{nxt:x};")
                    labels.add(nxt)
                elif nxt in self.entries:
                    out += ["  " + x for x in self.call(nxt)] + ["  return;"]
                else:
                    out.append(f"  RX_FAULT(0x{nxt:x}u, \"fell off translated code\");")
        out.append("  RX_UNREACHABLE();")
        out.append("}")
        text = "\n".join(out)
        # labels added late (gotos to non-adjacent fallthrough) need a definition
        for va in sorted(labels):
            if f"L_{va:x}: ;" not in text:
                text = text.replace(f"  /* {va:08x}:", f"L_{va:x}: ;\n  /* {va:08x}:", 1)
        return text + "\n"

    def survey(self) -> dict:
        """Linear sweep of every executable section: classify each decoded
        instruction as translatable or not. Coverage estimate only; it does
        not prove reachability or correctness."""
        self.surveying = True
        self.entries = set()
        total = ok = 0
        indirect = 0
        bad: dict[str, int] = {}
        for sec in self.pe.sections:
            if not sec["chars"] & (IMAGE_SCN_MEM_EXECUTE | IMAGE_SCN_CNT_CODE):
                continue
            va0 = self.base + sec["va"]
            buf = bytes(self.pe.image[sec["va"]: sec["va"] + max(sec["vsize"], 0)])
            off = 0
            while off < len(buf):
                got = False
                for ins in self.md.disasm(buf[off:], va0 + off):
                    got = True
                    off = ins.address - va0 + ins.size
                    total += 1
                    if ins.mnemonic in ("call", "jmp") and ins.operands and ins.operands[0].type != cx.X86_OP_IMM:
                        indirect += 1
                        bad["indirect call/jmp (needs build-time target table)"] = bad.get("indirect call/jmp (needs build-time target table)", 0) + 1
                        continue
                    try:
                        self.lift_insn(ins, 0)
                        ok += 1
                    except Unsupported as e:
                        k = str(e).split(" ")[0] if " " in str(e) and not str(e).startswith(("segment", "register")) else str(e)
                        bad[k] = bad.get(k, 0) + 1
                if not got:
                    off += 1  # undecodable byte (data in code); skip
        top = dict(sorted(bad.items(), key=lambda kv: -kv[1])[:40])
        return {
            "module": self.name,
            "input_sha256": hashlib.sha256(self.pe.data).hexdigest(),
            "input_size": len(self.pe.data),
            "image_base": f"0x{self.base:X}",
            "imports": self.pe.imports(),
            "sections": [{"name": s["name"], "va": f"0x{s['va']:X}", "vsize": s["vsize"], "chars": f"0x{s['chars']:X}"} for s in self.pe.sections],
            "linear_sweep_instructions": total,
            "translatable_by_current_lifter": ok,
            "coverage_percent": round(100.0 * ok / total, 2) if total else 0.0,
            "indirect_call_or_jump_sites": indirect,
            "unsupported_top": top,
            "note": "Linear sweep estimate. Data inside .text inflates counts; reachability, indirect targets, imports and runtime APIs are not resolved.",
        }

    def run(self, out_dir: Path, report_path: Path | None):
        exports = self.pe.exports()
        roots = [self.base + rva for rva in exports.values()]
        if not self.pe.is_dll and self.pe.entry_rva:
            roots.append(self.base + self.pe.entry_rva)
        self.discover(roots)
        imports = self.pe.imports()
        n = self.name
        out_dir.mkdir(parents=True, exist_ok=True)

        code = [f"/* GENERATED by tools/x86lift/x86lift.py — do not edit. Module: {n} */",
                "#include \"rx_runtime.h\"", ""]
        for e in sorted(self.functions):
            code.append(f"void rx_fn_{e:08x}(RxCtx *c);")
        code.append("")
        for e in sorted(self.functions):
            code.append(self.emit_function(e))

        # data image: only non-executable sections are emitted
        data = [f"/* GENERATED by x86lift — non-executable PE sections of {n}. */",
                "#include \"rx_runtime.h\"", ""]
        secs = []
        for s in self.pe.sections:
            if s["chars"] & (IMAGE_SCN_MEM_EXECUTE | IMAGE_SCN_CNT_CODE):
                continue
            raw = bytes(self.pe.image[s["va"]: s["va"] + min(s["rawsz"], s["vsize"] or s["rawsz"])])
            ident = f"{n}_sec_{len(secs)}"
            body = ",".join(str(b) for b in raw) or "0"
            data.append(f"static const uint8_t {ident}[] = {{{body}}};  /* {s['name']} */")
            secs.append((ident, s["va"], len(raw), max(s["vsize"], len(raw)), s["name"]))
        data.append(f"const RxSection {n}_sections[] = {{")
        for ident, va, rawlen, vsize, nm in secs:
            data.append(f"  {{\"{nm}\", 0x{va:X}u, {ident}, {rawlen}u, {vsize}u}},")
        data.append("};")
        data.append(f"const uint32_t {n}_section_count = {len(secs)}u;")
        data.append(f"const uint32_t {n}_image_base = 0x{self.base:X}u;")

        hdr = [f"/* GENERATED by x86lift — exports of {n}. */", "#pragma once", "#include \"rx_runtime.h\"",
               f"extern const RxSection {n}_sections[];", f"extern const uint32_t {n}_section_count;",
               f"extern const uint32_t {n}_image_base;"]
        for name, rva in sorted(exports.items()):
            hdr.append(f"void rx_fn_{self.base + rva:08x}(RxCtx *c);")
            hdr.append(f"#define {n}_{name} rx_fn_{self.base + rva:08x}")
        (out_dir / f"{n}_code.c").write_text("\n".join(code))
        (out_dir / f"{n}_data.c").write_text("\n".join(data) + "\n")
        (out_dir / f"{n}_exports.h").write_text("\n".join(hdr) + "\n")

        total = sum(len(f["insns"]) for f in self.functions.values())
        report = {
            "module": n,
            "input_sha256": hashlib.sha256(self.pe.data).hexdigest(),
            "image_base": f"0x{self.base:X}",
            "exports": {k: f"0x{self.base + v:X}" for k, v in sorted(exports.items())},
            "imports": imports,
            "functions": len(self.functions),
            "instructions": total,
            "mnemonics": dict(sorted(self.mnemonics.items())),
            "unsupported": self.unsupported,
            "fully_translated": not self.unsupported and not imports,
        }
        if report_path:
            report_path.write_text(json.dumps(report, indent=2) + "\n")
        return report


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("input")
    ap.add_argument("--name", required=True)
    ap.add_argument("--out")
    ap.add_argument("--report")
    ap.add_argument("--survey", action="store_true", help="coverage survey only; writes --report, generates no code")
    a = ap.parse_args(argv)
    pe = PE(Path(a.input).read_bytes())
    if a.survey:
        rep = Lifter(pe, a.name).survey()
        text = json.dumps(rep, indent=2) + "\n"
        if a.report:
            Path(a.report).write_text(text)
        print(text)
        return 0
    if not a.out:
        ap.error("--out is required unless --survey")
    rep = Lifter(pe, a.name).run(Path(a.out), Path(a.report) if a.report else None)
    print(json.dumps({k: rep[k] for k in ("module", "functions", "instructions", "unsupported", "fully_translated")}))
    return 0 if rep["fully_translated"] else 2


if __name__ == "__main__":
    sys.exit(main())
