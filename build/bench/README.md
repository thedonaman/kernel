# Kernel/system benchmark suite

`run.sh <label>` captures a repeatable set of kernel/system measurements into
`results/<label>/`:

- desktop idle CPU with all normal windows minimized;
- glxgears/glxinfo on the visible desktop;
- fio sequential and random I/O (three repetitions for random I/O);
- ioping latency (three repetitions);
- hackbench, stress-ng CPU/VM, cyclictest idle and under CPU load (three
  repetitions each);
- a memory-pressure run that forces swap, with swapin/swapout counters;
- boot time, command line, sysctls and the workqueue warning count.

## Isolation

The agent TUI and Firefox continuously repaint through llvmpipe on this
VirtualBox guest.  That costs ~2.5 CPU cores and hides every other effect, so:

1. Desktop-idle and glxgears run with **all normal windows minimized** via the
   Cinnamon D-Bus `Eval` interface.  Cinnamon itself then costs ~8% CPU.
2. Heavy CPU/disk/memory tests run on a **spare VT**, where Cinnamon performs
   no rendering at all (verified 0%).
3. The original VT and the windows that the script minimized are restored on
   exit.

If `SUDO_ASKPASS`/`chvt` is unavailable, the desktop stays visible (quiescent)
and the summary says so.

## Interpreting results

This guest runs on a VirtualBox VDI backed by the host; writeback and host
scheduling create large run-to-run variance:

- fio sequential writes have ranged from ~95 to ~750 MiB/s for identical runs;
- ioping average latency from ~0.18 ms to ~2.6 ms depending on writeback;
- cyclictest maxima contain host preemption outliers of 100-500 ms while the
  average stays below 1 ms.

Use medians of repeated runs, and treat differences below roughly 20% as noise
unless a mechanism explains them.  `baseline-run1/` is the first capture before
window isolation was added; its heavy-test numbers are valid but its idle and
glxgears numbers are not.  It is kept only as evidence of run-to-run variance.
