"""Run every testbench in Vivado's simulator (xsim) from the command line.

    python tools/run_tests.py                 # all testbenches, one after another
    python tools/run_tests.py tb_game_fsm     # only the ones named
    python tools/run_tests.py -j 6            # 6 testbenches at a time (1 core each)
    python tools/run_tests.py --quick         # everything except the slow tb_top
    python tools/run_tests.py --dir sim_run2  # use another run folder, e.g. so two
                                              # sessions do not overwrite each other

xsim runs one simulation on one core, so -j helps a whole regression but not
a single slow testbench. tb_top (the whole design with real VGA timing) is
therefore run as parts, tb_top-std, -xl, -timed, -super (its +part_...
plusarg), which -j runs side by side; asking for plain "tb_top" runs every
part in one simulation, as Vivado does.

Each testbench is compiled together with every design source, elaborated and
run in sim_run/<tb>/ (the .mem ROM files are copied there, because
$readmemh opens them relative to the run folder). A testbench passes when it
prints "PASS" and xsim reports no error; the log is sim_run/<tb>/run.log.
tb_top also writes its .ppm screenshots there.

Needs Vivado; set VIVADO_BIN if it is not in C:/Xilinx/Vivado/2024.1/bin.
"""
import argparse
import glob
import os
import shutil
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor, as_completed

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, ".."))
SRC = os.path.join(REPO, "pacman_EC311.srcs", "sources_1", "new")
TB = os.path.join(REPO, "pacman_EC311.srcs", "sim_1", "new")
RUN = os.path.join(REPO, "sim_run")
BIN = os.environ.get("VIVADO_BIN", "C:/Xilinx/Vivado/2024.1/bin")


def tool(name):
    ext = ".bat" if os.name == "nt" else ""
    return os.path.join(BIN, name + ext)


def run(cmd, cwd, log):
    # a private temp folder per run, so parallel xelab/xsim runs never share one
    env = dict(os.environ)
    tmp = os.path.join(cwd, "tmp")
    os.makedirs(tmp, exist_ok=True)
    env["TEMP"] = env["TMP"] = tmp
    p = subprocess.run(cmd, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                       text=True, shell=(os.name == "nt"), env=env)
    log.write(p.stdout)
    return p.returncode, p.stdout


TOP_PARTS = ["std", "xl", "timed", "super"]


def one(tb, run_dir):
    d = os.path.join(run_dir, tb)
    module, _, part = tb.partition("-")          # "tb_top-xl" -> tb_top, +part_xl
    shutil.rmtree(d, ignore_errors=True)
    os.makedirs(d)
    for m in glob.glob(os.path.join(SRC, "*.mem")):
        shutil.copy(m, d)
    srcs = sorted(glob.glob(os.path.join(SRC, "*.v")))
    t0 = time.time()
    with open(os.path.join(d, "run.log"), "w") as log:
        rc, _ = run([tool("xvlog"), "--nolog"] + srcs + [os.path.join(TB, module + ".v")], d, log)
        if rc:
            return "COMPILE ERROR", time.time() - t0
        rc, _ = run([tool("xelab"), "--nolog", "-debug", "off", "-s", "snap", module], d, log)
        if rc:
            return "ELAB ERROR", time.time() - t0
        rc, out = run([tool("xsim"), "--nolog", "snap", "-R"] +
                      (["-testplusarg", "part_" + part] if part else []), d, log)
    ok = rc == 0 and "PASS" in out and "FAIL" not in out and "Fatal" not in out
    return ("PASS" if ok else "FAIL"), time.time() - t0


def main():
    ap = argparse.ArgumentParser(description="run the xsim testbenches")
    ap.add_argument("names", nargs="*", help="testbenches to run (default: all)")
    ap.add_argument("-j", "--jobs", type=int, default=1, help="testbenches run at the same time")
    ap.add_argument("--quick", action="store_true", help="leave out tb_top (about 30 min)")
    ap.add_argument("--dir", default=RUN, help="run folder (default: sim_run)")
    a = ap.parse_args()
    run_dir = os.path.abspath(a.dir)
    names = a.names or sorted(os.path.splitext(os.path.basename(f))[0]
                              for f in glob.glob(os.path.join(TB, "tb_*.v")))
    # tb_frame_dump is a helper (no PASS line); tb_top is slow but included
    if not a.names:                               # whole regression: tb_top in parts
        names = [m for n in names for m in (["tb_top-" + p for p in TOP_PARTS] if n == "tb_top" else [n])]
    names = [n for n in names if n != "tb_frame_dump" and not (a.quick and n.startswith("tb_top"))]
    names.sort(key=lambda n: not n.startswith("tb_top"))   # the slow ones start first
    results = []
    with ThreadPoolExecutor(max_workers=max(1, a.jobs)) as pool:
        jobs = {pool.submit(one, n, run_dir): n for n in names}
        for f in as_completed(jobs):
            n = jobs[f]
            res, sec = f.result()
            results.append((n, res))
            print(f"{n:20s} {res:14s} {sec:6.1f} s", flush=True)
    bad = [n for n, r in results if r != "PASS"]
    print(f"\n{len(results) - len(bad)}/{len(results)} passed" + (f"; failing: {', '.join(bad)}" if bad else ""))
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
