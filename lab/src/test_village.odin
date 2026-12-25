package lab

import "core:fmt"
import "core:strings"

/*
 * The village (VILLAGE.md slices 3 to 10, scenario_village.odin): a week
 * of days and nights, every check passing (79 of them):
 * a meal taken to work and eaten there, each household eating from its own
 * larder, nobody going without; and each person's bed and larder, just
 * like its neighbours', known to it by where it is (KNOWLEDGE.md decision
 * 18), not taken for another like it.
 */

test_village :: proc() {
	w := test_world(101)
	village := autorelease(village_init_with_world(w, test_committer(w)))
	bg_check(village_error(village) == "")
	village_run(village)
	bg_check(len(village_results(village)) == 80 && village_failure_count(village) == 0)
	/* at 02:00 on the last night: everyone's sleep is of its own bed (one up
	 * at its hearth for a meal, woken hungry, aside) */
	for v in village.people {
		if agency_intends(village.agency, v.id, "eat_when_hungry") do continue
		bed := world_location_of(w, v.bed)
		me  := world_location_of(w, v.id)
		bg_check(abs(bed.x - me.x) <= 1 && abs(bed.y - me.y) <= 1)
	}
	/* twelve people in four households */
	bg_check(len(village.people) == 12)
}


/* The village saved mid-morning and restored: the save again is the same,
 * and the two, run on, stay the same, everything each keeps compared
 * (state_hash). */
test_village_restored :: proc() {
	VILLAGE_SAVED  :: 8 * VILLAGE_HOUR      /* everyone up and on its way to work */
	VILLAGE_GONE   :: 9 * VILLAGE_HOUR
	world := test_world(101)
	bg_check(world != nil)
	if world == nil do return
	village := autorelease(village_init_with_world(world, test_committer(world)))
	village_step_until(village, VILLAGE_SAVED)
	text := strings.clone(save(world, village.committer, village_saved_systems(village)))
	defer delete(text)
	error: string
	again := autorelease(village_restored(text, village, &error))
	bg_check(again != nil)
	if again == nil do return
	resaved := save(again.world, again.committer, village_saved_systems(again))
	test_saves_part(text, resaved)
	bg_check(resaved == text)
	village_step_until(village, VILLAGE_GONE)
	village_step_until(again, VILLAGE_GONE)
	a := save(world, village.committer, village_saved_systems(village))
	b := save(again.world, again.committer, village_saved_systems(again))
	test_saves_part(a, b)
	bg_check(a == b)
	bg_check(state_hash(world, village_saved_systems(village)) == state_hash(again.world, village_saved_systems(again)))
}


/* Where two saves part, the first line of each kind that differs, printed. */
@(private = "file")
test_saves_part :: proc(a: string, b: string) {
	if a == b do return
	la, lb := strings.split_lines(a, context.temp_allocator), strings.split_lines(b, context.temp_allocator)
	last := ""
	shown := 0
	for line, k in la {
		other := lb[k] if k < len(lb) else ""
		if line == other do continue
		words := strings.fields(line, context.temp_allocator)
		kind  := strings.join(words[:min(3, len(words))], " ", context.temp_allocator)
		if kind == last do continue
		last = kind
		fmt.printf("    line %d: %s\n    restored: %s\n", k + 1, line, other)
		shown += 1
		if shown == 8 || len(la) != len(lb) do break
	}
}
