class_name MinHeap
extends RefCounted
## A binary heap of (key, value) pairs, smallest key first.

var k := PackedFloat64Array()
var v := PackedInt32Array()


func size() -> int:
	return k.size()


func push(key: float, val: int) -> void:
	k.append(key); v.append(val)
	var i := k.size() - 1
	while i > 0:
		var p := (i - 1) >> 1
		if k[p] <= key: break
		k[i] = k[p]; v[i] = v[p]; i = p
	k[i] = key; v[i] = val


## Removes the smallest; read top_key / top_val first.
func pop() -> void:
	var n := k.size() - 1
	var lk := k[n]; var lv := v[n]
	k.resize(n); v.resize(n)
	if n == 0: return
	var i := 0
	while true:
		var l := 2 * i + 1; var r := l + 1; var m := -1; var mk := lk
		if l < n and k[l] < mk: m = l; mk = k[l]
		if r < n and k[r] < mk: m = r; mk = k[r]
		if m < 0: break
		k[i] = k[m]; v[i] = v[m]; i = m
	k[i] = lk; v[i] = lv


func top_key() -> float:
	return k[0]


func top_val() -> int:
	return v[0]
