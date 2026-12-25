package lab

import "core:fmt"
import "core:slice"
import "core:strings"

import tri "../../triangle/odin/triangle"

/*
 * Random legal actions on small worlds (REVIEW.md §4.6): two workers and
 * what lies about them, each in turn doing something off its menu, for some
 * rounds. Whatever they do, no unit there was and no gram is made or lost, a save
 * restored saves and hashes the same, a group refused leaves the state as
 * it was, and the same seed does the same again.
 */

@(private = "file")
RANDOM_ROUNDS :: 120

/* What there is of each unit, and of mass, the workers' own aside: a line
 * a unit, in name order. */
@(private = "file")
test_holdings :: proc(w: ^World) -> string {
	units := make(map[string]i64, context.temp_allocator)
	names := make([dynamic]string, context.temp_allocator)
	grams: i64
	bodies := world_kind_named(w, "Body")
	for e: u64 = 1; e < world_next_id(w); e += 1 {
		id := Entity_ID(e)
		if world_info(w, id) == nil || world_record(w, world_kind_named(w, "Agent"), id) != nil do continue
		if world_record(w, bodies, id) == nil do continue
		grams += world_mass_of(w, id)
		name := string(world_unit_of(w, id))
		if !(name in units) do append(&names, name)
		units[name] += world_units_of(w, id)
	}
	slice.sort(names[:])
	out := strings.builder_make(context.temp_allocator)
	for name in names do fmt.sbprintf(&out, "%s %d\n", name, units[name])
	fmt.sbprintf(&out, "%dg\n", grams)
	return strings.to_string(out)
}


/* One world run through from a seed: its state hash at the end, and how many
 * actions it did. */
@(private = "file")
test_random_world :: proc(seed: u64) -> (hash: u64, done: int, kinds: int) {
	w  := test_world(seed)
	c  := test_committer(w)
	s  := autorelease(scheduler_init_with_world(w, c))
	committer_set_tracing(c, false)
	acts := activities_with_world(w, c)
	scheduler_set_activities(s, activities_as_activity_clock(acts))
	g  := proposal_group_group_with_phase(.System, "setup: two workers, and what lies about them")
	workers := [2]Entity_ID{proposal_group_create(g, "worker", "Ada", on_tile(3, 3, 0)), proposal_group_create(g, "worker", "Bo", on_tile(4, 3, 0))}
	bin := proposal_group_create(g, "bin", nil, on_tile(3, 4, 0))
	for thing in ([?]cstring{"nails_30", "nails_30"}) do proposal_group_create(g, thing, nil, in_(bin))
	for thing in ([?]cstring{"nails_30", "backpack", "basket", "bin", "spanner_19", "gland_nut"}) {
		proposal_group_create(g, thing, nil, on_tile(4, 4, 0))
	}
	committer_submit(c, g)
	scheduler_run_until(s, time_make(1))
	bg_check(proposal_group_applied(g))
	for &e in workers do e = proposal_group_id_for(g, e)

	had  := strings.clone(test_holdings(w), context.temp_allocator)
	rng  := mix(seed)
	tc   := world_tri(w)
	family := tri.family_index(tc, "operations")
	Drawn :: struct {name: cstring, item, destination: bool}
	ops := make([dynamic]Drawn, context.temp_allocator)
	for i in 0 ..< tri.index_count(family) {
		roles := tri.at(tc, tri.index_pattern(family, i), "roles")
		append(&ops, Drawn{cstring(tri.index_tag(family, i)), tri.at(tc, roles, "item") != nil, tri.at(tc, roles, "destination") != nil})
	}
	seen := make(map[string]bool, context.temp_allocator)
	for round in 0 ..< RANDOM_ROUNDS {
		me   := workers[round % 2]
		/* something of its menu's: an operation, and things in its reach
		 * for its roles, drawn till they match (a whole menu is thousands
		 * of matches) */
		reach: [64]Entity_ID
		n := fitting(view_reachable(view_of(me, w), raw_data(reach[:]), len(reach)), len(reach), "things in reach")
		name, error: string
		for try := 0; try < 60 && n > 0; try += 1 {
			rng = mix(rng)
			op     := ops[uint(rng % u64(len(ops)))]
			action := action_make(world_intern(w, op.name), me, reach[uint((rng >> 16) % u64(n))] if op.item else NO_ENTITY,
			                      reach[uint((rng >> 32) % u64(n))] if op.destination else NO_ENTITY)
			result: tri.Match_Result
			if match_action(w, action, &result, nil) == .Incompatible do continue
			if perform(w, c, action, i64(1 + (rng >> 48) % 9), &error) == nil do continue
			name       = string(op.name)
			seen[name] = true
			done += 1
			break
		}
		scheduler_run_until(s, time_make(world_time(w).ms + 5000))
		lost := false
		have := test_holdings(w)
		/* a strip cut from a pack is new, of the pack's mass: nothing else is */
		for line in strings.split_lines(had, context.temp_allocator) do if !strings.contains(have, line) do lost = true
		if lost {
			fmt.printf("    seed %d, round %d, %s: had\n%s    has\n%s", seed, round, name, had, have)
			bg_check(false)
			return
		}
		/* refused whole: a gram from nowhere, after a move that alone would do */
		if round % 10 == 5 {
			before := world_state_hash(w)
			bad := proposal_group_group_with_phase(.System, "t")
			proposal_group_move_to(bad, whole(me), on_tile(8, 8, 0))
			proposal_group_set_of_to(bad, "Body.mass", whole(bin_of(w)), 1)
			committer_submit(c, bad)
			committer_commit_boundary(c)
			bg_check(!proposal_group_applied(bad) && world_state_hash(w) == before)
		}
		if round % 20 == 19 {
			text := strings.clone(save(w, c, nil), context.temp_allocator)
			c2: ^Committer
			w2 := test_restore(text, world_content_build(w), &c2, &error)
			bg_check(w2 != nil && save(w2, c2, nil) == text && world_state_hash(w2) == world_state_hash(w))
		}
	}
	return world_state_hash(w), done, len(seen)
}

@(private = "file")
bin_of :: proc(w: ^World) -> Entity_ID {
	return Entity_ID(store_entity_at_index(world_store_for_kind(w, world_kind_named(w, "Container")), 0))
}


test_random_actions :: proc() {
	did, kinds := 0, 0
	for seed: u64 = 1; seed <= 6; seed += 1 {
		hash, done, many := test_random_world(seed)
		did  += done
		kinds = max(kinds, many)
		if seed <= 2 {
			again, _, _ := test_random_world(seed)
			bg_check(again == hash)
		}
	}
	bg_check(did > 6 * RANDOM_ROUNDS / 3 && kinds >= 6)
}
