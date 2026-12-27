#!/usr/bin/env python3
"""mkconfig.py <riscv-arch-test checkout> <out dir> <gcc prefix> <sail_riscv_sim>

Describes 3-SIPP-EN to the RISC-V Architectural Certification Tests. The core has no CSR
file and no traps, so the suite's setup for cores without Zicsr is used: only unprivileged
tests are selected and the test programs contain no trap handler and no CSR access.
"""
import json, os, re, sys, yaml
act, out, gcc, sail = sys.argv[1:5]
base = f"{act}/config/cores/cvw/cvw-rv32i"                      # RV32I without Zicsr
dev = f"{act}/config/cores/hazard3/hazard3-rv32imacb-u-pmp"     # memory map and test devices as in verif/tb/vtop.cpp
name = "sipp-en3"
os.makedirs(out, exist_ok=True)

# ---- UDB description ---------------------------------------------------------------
d = yaml.safe_load(open(f"{base}/cvw-rv32i.yaml"))
d["name"] = name
d["description"] = "3-SIPP-EN: RV32IMAC_Zifencei, no Zicsr, no traps"
# "Sm" must stay: the description format needs a privilege level. No Sm test is selected.
# The custom-0 packet instructions have no tests here.
d["implemented_extensions"] += [{"name": n, "version": v} for n, v in (
    ("M", "= 2.0"), ("Zmmul", "= 1.0.0"), ("A", "= 2.1.0"), ("Zaamo", "= 1.0.0"), ("Zalrsc", "= 1.0.0"),
    ("C", "= 2.0"), ("Zca", "= 1.0.0"), ("Zifencei", "= 2.0"))]
h = yaml.safe_load(open(f"{dev}/hazard3-rv32imacb-u-pmp.yaml"))["params"]
p = d["params"]
for k in ("LRSC_MISALIGNED_BEHAVIOR", "LRSC_RESERVATION_STRATEGY", "LRSC_FAIL_ON_NON_EXACT_LRSC", "LRSC_FAIL_ON_VA_SYNONYM",
          "MISALIGNED_AMO"):
    p[k] = h[k]
p.update({
    "NON_STANDARD_EXTENSION_IMPLEMENTED": True,
    "MUTABLE_MISA_A": False, "MUTABLE_MISA_C": False, "MUTABLE_MISA_M": False,   # required fields; there is no misa
    "MISALIGNED_LDST": True, "MISALIGNED_LDST_EXCEPTION_PRIORITY": "low",
    "MISALIGNED_MAX_ATOMICITY_GRANULE_SIZE": 0, "MISALIGNED_SPLIT_STRATEGY": "custom",
})
with open(f"{out}/{name}.yaml", "w") as f: yaml.safe_dump(d, f, sort_keys=False)

# ---- Sail reference model ----------------------------------------------------------
j = json.loads(re.sub(r"^\s*//.*$", "", open(f"{dev}/sail.json").read(), flags=re.M))
j["base"]["misa"].update({"implemented": False, "has_non_standard_extensions": False})
m = j["memory"]
m["pmp"].update({"count": 0, "usable_count": 0})
m["misaligned"]["exceptions"]["load_store"] = {"None": None}
m["regions"][1]["attributes"]["misaligned_exceptions"]["load_store"] = {"None": None}
j["platform"]["reservation"].update({"reservation_set_size_exp": 2, "require_exact_reservation_addr": True,
                                     "invalidate_on_same_hart_store": True, "invalidate_on_xret": False})
e = j["extensions"]
for k in ("B", "U", "Zicsr", "Zicntr", "Zcb", "Zba", "Zbb", "Zbs", "Zbc", "Zbkb", "Zbkc", "Zbkx", "Zihintntl", "Zihintpause"):
    e[k]["supported"] = False
json.dump(j, open(f"{out}/sail.json", "w"), indent=1)

# ---- macros, linker script, framework file ---------------------------------------
s = open(f"{dev}/rvmodel_macros.h").read()
s = s.replace("#define STANDARD_SM_SUPPORTED\n", "")                                # no machine-mode CSRs, no trap handler
s = re.sub(r"#define RVMODEL_BOOT .*?\n\n", "", s, flags=re.S)
s = re.sub(r"#define RVMODEL_ACCESS_FAULT_ADDRESS_\w+ .*\n", "", s)
open(f"{out}/rvmodel_macros.h", "w").write(s)
open(f"{out}/link.ld", "w").write(open(f"{dev}/link.ld").read())
open(f"{out}/test_config.yaml", "w").write(f"""name: {name}
compiler_exe: {gcc}gcc
objdump_exe: {gcc}objdump
ref_model_exe: {sail}
udb_config: {name}.yaml
linker_script: link.ld
dut_include_dir: .
include_priv_tests: False
""")
print(out, name)
