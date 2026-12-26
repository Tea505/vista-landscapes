@tool
class_name VistaJobs
extends RefCounted
## Spreads row-by-row work over the processor's cores.
##
## A build spends most of its time in loops over every cell of a grid. Each row can be
## worked out on its own, so the grid is cut into bands of rows and each band runs on its
## own thread. The results come back in order, so the outcome is exactly the same as one
## thread would give.

## Turn off to run everything on one thread (for comparing, or for hunting a fault).
static var enabled := true


## Runs fn(first_row, end_row) for bands that together cover 0..rows, and returns what each
## band returned, in order. fn must only write to things it made itself.
## `first` shifts the rows: the bands then cover first..first + rows.
static func bands(rows: int, fn: Callable, min_rows: int = 24, first: int = 0) -> Array:
	var count := clampi(OS.get_processor_count(), 1, 16)
	count = mini(count, maxi(rows / maxi(min_rows, 1), 1))
	var out := []
	out.resize(count)
	if count <= 1 or not enabled:
		out.resize(1)
		out[0] = fn.call(first, first + rows)
		return out
	var run := func(b: int) -> void:
		out[b] = fn.call(first + rows * b / count, first + rows * (b + 1) / count)
	var id := WorkerThreadPool.add_group_task(run, count, -1, true, "Vista rows")
	WorkerThreadPool.wait_for_group_task_completion(id)
	return out


## Waits for a task to end, from the main thread. A task that asks the main thread for
## something (a picture to paint a tree from, or anything of the rendering server) waits
## for the answer, so a plain wait here would never end: the game would hang on quitting
## while a landscape was still being made. The answers are given while waiting.
static func finish(task: int) -> void:
	while not WorkerThreadPool.is_task_completed(task):
		VistaTreeTextures.serve(VistaTrees.halt)
		RenderingServer.force_sync()
		OS.delay_usec(500)
	WorkerThreadPool.wait_for_task_completion(task)


## Joins one of the arrays each band returned (band results are lists of packed arrays)
## back into a single array.
static func join(parts: Array, index: int) -> Variant:
	var first = parts[0][index]
	for b in range(1, parts.size()):
		first.append_array(parts[b][index])
	return first
