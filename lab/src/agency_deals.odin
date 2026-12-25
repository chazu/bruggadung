package lab

/*
 * Asking and negotiation (NEGOTIATION.md; content/deals/).
 *
 * Asking is a general method: when no method of the agent's goal holds,
 * and a method's precondition wants something in its hand, the agent asks
 * someone it knows for a thing like it, if the goal is worth more than
 * asking costs it (BG_ASK_COST and its pride). What it asks for is the
 * slot's pattern with its place loosened, method by method in rank order;
 * told there is nothing like one, it asks the same one for the next.
 *
 * Every asking is a negotiation over a deal: a gift, in kind, a loan, a
 * sale. Each side values a deal in the units of value (AGENCY.md decision
 * 16): the one asked, what the deal brings back (kindness, as much again as
 * far as it trusts the asker, coins) less what parting costs it (its value,
 * raised by its need, and by how little it has of it at home); the asker,
 * what the thing is worth to it (raised by its need) less what the deal
 * costs (its pride, as much again as it means to return, coins). Each
 * round, each side's target falls from the best a deal could be worth to
 * it toward nothing, slower the shrewder it is, reaching it once its
 * patience is spent: it agrees to what meets its target, or offers what
 * meets it and is worth least to itself, or, its patience spent, walks
 * away.
 *
 * Agreed, the one asked hands it over (`handed_over`, a commitment of an
 * hour; a loan of the very thing is lent, `lent_out`: it stays its own, in
 * the asker's keeping till it is given back); the asker owes as much again (`repaid_in_kind`), for a loan by its
 * term, in kind within a fortnight if its reciprocity has it, and for a
 * sale at once, in coins. Each side remembers what is owed (`Owed`):
 * repaid, the creditor trusts the debtor more; unrepaid by the date, less,
 * and it goes and asks for it back (`asked_back`): a demand, haggled over how
 * much now and what new term; refused, it gives it up, and tells those it is
 * loyal to (`debt_told`).
 *
 * A duty's goal asks only the household the duty is done for, for the use of
 * a means of it (agency_ask_household): agreed or refused at once, nothing
 * owed.
 */

import "core:fmt"
import "core:strings"
import tri "../../triangle/odin/triangle"

BG_MAX_TALKS   :: 8                       /* talks kept: past it, the oldest that is over is forgotten; one under
                                             way never is, and the list grows */
BG_ASK_COST    :: 30                      /* what asking costs anyone, before its pride (dB) */
BG_ASK_PEOPLE  :: 3                       /* whom it asks, each time it takes the goal up */
BG_DEAL_WAIT   :: i64(5000)               /* ms it waits for the other's answer */
BG_HANDOVER    :: i64(3600000)            /* ms: an hour to hand over what was agreed */
BG_IN_KIND     :: i64(14 * 86400000)      /* a debt in kind is repaid within a fortnight */
BG_SPARE       :: 5                       /* it repays in kind only with five times as much at home */
BG_RECALL      :: i64(7 * 86400000)       /* a debt past its date is asked for back within a week, then given up */
BG_WARNING     :: i64(2 * 86400000)       /* and those told of it, within two days */
BG_REPAID      :: 3                       /* trust gained in one who repays */
BG_COIN_TENTHS :: 25                      /* what a coin is worth to one who knows no price of food, in tenths of a point */
BG_ASK_FRESH   :: i64(60000)              /* ms: one seen no longer ago than this is gone to where it is */
BG_ASK_WAIT    :: i64(600000)             /* ms: waiting at someone's house for them to come home, it looks again so often */
BG_ASK_WAITS   :: i64(3600000)            /* ms: and waits an hour at most, then counts them asked */
BG_ASK_HOME    :: i32(8)                  /* tiles: as near as what is its own must be for it to give from it (at home) */

Deal_Kind :: enum u8 {
	None,
	Gift,
	In_Kind,
	Loan,
	For_Coins,
	Repay,                   /* a debt asked for back: so many now, the rest by a new term */
	Use,                     /* the use of it, for a duty done for the one asked too */
}

/* A deal over a thing (content/deals/'s #Deal). */
Deal :: struct {
	kind:  Deal_Kind,
	same:  bool,             /* a loan of the very thing */
	extra: i32,              /* a loan's interest, in things like it */
	term:  i64,              /* a loan's term, or a use's, ms */
	sum:   i32,              /* a sale's coins, in all */
	now:   i32,              /* a repayment's: how many at once */
}

Talk_State :: enum u8 {
	Open,
	Agreed,
	Ended,
	None_Like,               /* asked, the other had nothing like it */
	Waiting,                 /* the asker's: at their house, for them to come home */
}

/* A negotiation the agent is in, as the asker or the one asked. */
Talk :: struct {
	with:    u32,            /* referent */
	asking:  bool,
	state:   Talk_State,
	goal:    cstring,        /* interned: the asker's goal it is for */
	what:    cstring,        /* interned: what is asked for, a pattern */
	units:   i32,
	wanting: i32,            /* the need it is for, as the asker said it */
	rounds:  i32,            /* the deals this side has proposed */
	want:    i32,            /* the asker's: which of its goal's wants */
	last:    Deal,           /* the last deal proposed, by either */
	demand:  bool,           /* over a debt past its date: the asker is owed it */
	since:   i64,            /* ms */
}

Owed_Kind :: enum u8 {
	Hand_Over,               /* the agent hands it to `other`, as agreed */
	Debt,                    /* the agent owes it `other` */
	Credit,                  /* `other` owes it the agent */
}

/* How a debt stands (NEGOTIATION.md decision 16). */
Owed_Stage :: enum u8 {
	Running,
	Late,                    /* past its date: the lender asks for it back */
	Refused,                 /* refused, or never had back: the lender tells those close to it */
}

/* What is owed, by the agent or to it (NEGOTIATION.md decision 8). */
Owed :: struct {
	kind:     Owed_Kind,
	other:    u32,           /* referent */
	what:     cstring,       /* interned: a pattern */
	units:    i32,           /* how many, still; 0, given, to be said */
	explicit: bool,          /* a loan or a sale, not in kind */
	due:      i64,           /* ms */
	since:    i64,           /* ms */
	stage:    Owed_Stage,
	back:     i64,           /* handing over what is lent: ms it is lent till; 0, given */
}

/* One side's view of a negotiation: what it values the thing at, and its
 * dispositions. */
@(private = "file")
Deal_Side :: struct {
	giving:      bool,
	base:        i32,        /* a thing's value to it, at ease */
	full:        i32,        /* and raised by its needs */
	units:       i32,
	pct:         i32,        /* giving: what parting costs, by its stock, percent */
	price:       i32,        /* coins a unit, by the thing's pricing; 0, none */
	kindness:    i32,
	trust:       i32,        /* in the other */
	pride:       i32,
	reciprocity: i32,
	honesty:     i32,
	shrewd:      i32,
	patience:    i32,
	coins:       i64,        /* asking: the coins it holds */
	coin:        i32,        /* what a coin is worth to it, in tenths of a point */
	consumed:    bool,       /* used up: lent only by quantity */
	demand:      bool,       /* over a debt: `giving`, the debtor's side */
	explicit:    bool,       /* a debt agreed (a loan, a sale), not in kind */
	have:        i32,        /* the debtor's: how many it has to give now */
}


/* --- C buffers (as agency_agency.odin's) ------------------------------------------------ */

@(private = "file")
dput :: proc(buf: []u8, s: string) {
	n := min(len(s), len(buf) - 1)
	copy(buf[:n], s[:n])
	buf[n] = 0
}

@(private = "file")
dstr :: proc(buf: []u8) -> string {
	return string(cstring(raw_data(buf)))
}

@(private = "file")
dtext :: proc(tc: ^tri.Content, node: ^tri.Node, path: cstring, buf: []u8) -> bool {
	tmp: [256]u8

	v := tri.at(tc, node, path) if node != nil && path != nil else node
	if v == nil do return false
	tri.print(tc, v, raw_data(tmp[:]), size_of(tmp))
	n := len(dstr(tmp[:]))
	if n < 2 || tmp[0] != '"' || tmp[n - 1] != '"' do return false
	dput(buf, string(tmp[1:n - 1]))
	return true
}

@(private = "file")
dint :: proc(tc: ^tri.Content, node: ^tri.Node, path: cstring, fallback: i64) -> i64 {
	lo, hi: i64
	v := tri.at(tc, node, path) if node != nil else nil
	if v == nil || tri.node_interval(v, &lo, &hi) == 0 || lo != hi do return fallback
	return lo
}

@(private = "file")
dbound :: proc(b: [^]Slot_Binding, n: i32, slot: string) -> u32 {
	for i: i32 = 0; i < n; i += 1 do if string(b[i].slot) == slot do return b[i].referent
	return 0
}

@(private = "file")
is_type :: proc(tc: ^tri.Content, node: ^tri.Node, name: cstring) -> bool {
	t := tri.type_named(tc, name)
	return node != nil && t != 0 && tri.subtype(tc, tri.node_type(node), t) != 0
}


/* --- deals ---------------------------------------------------------------------------- */

deal_text :: proc(d: Deal) -> string {
	switch d.kind {
	case .Gift:      return "#Gift"
	case .In_Kind:   return "#InKind"
	case .Loan:      return fmt.tprintf("#Loan & {{ back: \"%s\", extra: %d, term: %dms }}", "same" if d.same else "like", d.extra, d.term)
	case .For_Coins: return fmt.tprintf("#ForCoins & {{ sum: %d }}", d.sum)
	case .Repay:     return fmt.tprintf("#Repay & {{ now: %d, term: %dms }}", d.now, d.term)
	case .Use:       return fmt.tprintf("#Use & {{ term: %dms }}", d.term)
	case .None:
	}
	return "#Deal"
}

/* How a deal reads in a log. */
deal_name :: proc(d: Deal) -> string {
	switch d.kind {
	case .Gift:      return "a gift"
	case .In_Kind:   return "in kind"
	case .Loan:
		return fmt.tprintf("a loan%s%s, back in %dd", " of the very thing" if d.same else "",
		                   fmt.tprintf(", %d more", d.extra) if d.extra > 0 else "", d.term / 86400000)
	case .For_Coins: return fmt.tprintf("for %d coins", d.sum)
	case .Repay:     return fmt.tprintf("%d back now, the rest in %dd", d.now, d.term / 86400000)
	case .Use:       return "the use of it"
	case .None:
	}
	return "no deal"
}

@(private = "file")
deal_of :: proc(tc: ^tri.Content, node: ^tri.Node) -> Deal {
	back: [16]u8
	if is_type(tc, node, "#Gift") do return {kind = .Gift}
	if is_type(tc, node, "#InKind") do return {kind = .In_Kind}
	if is_type(tc, node, "#Loan") {
		return {kind = .Loan, same = dtext(tc, node, "back", back[:]) && dstr(back[:]) == "same",
		        extra = i32(dint(tc, node, "extra", 0)), term = dint(tc, node, "term", BG_LOAN_TERM)}
	}
	if is_type(tc, node, "#Repay") do return {kind = .Repay, now = i32(dint(tc, node, "now", 0)), term = dint(tc, node, "term", 0)}
	if is_type(tc, node, "#Use") do return {kind = .Use, term = dint(tc, node, "term", 0)}
	if is_type(tc, node, "#ForCoins") do return {kind = .For_Coins, sum = i32(dint(tc, node, "sum", 0))}
	return {}
}


/* What a deal is worth to this side (NEGOTIATION.md decision 5); false if
 * it can't be (a loan of the very thing used up, coins it hasn't). */
@(private = "file")
deal_value :: proc(s: ^Deal_Side, d: Deal) -> (i32, bool) {
	tf := s.trust + BG_TRUST_LIMIT      /* 0 to twice the limit: how far it trusts the other */
	if d.kind == .Loan && d.same && s.consumed do return 0, false
	if s.demand do return debt_value(s, d)
	if s.giving {
		cost := s.full * s.units * s.pct / 100
		back: i32
		switch d.kind {
		case .Gift:      back = s.kindness
		case .In_Kind:   back = s.base * s.units * tf / (2 * BG_TRUST_LIMIT) + s.kindness / 2
		/* interest is unkind: so much less, for each more, as it is kind */
		case .Loan:      back = s.base * (s.units + d.extra) * tf / (2 * BG_TRUST_LIMIT) - s.kindness * d.extra / 2
		case .For_Coins:
			if s.coins < i64(d.sum) do return 0, false
			back = d.sum * s.coin / 10
		case .Repay, .Use, .None: return 0, false      /* a use isn't haggled over (agency_use_asked) */
		}
		return back - cost, true
	}
	gain := s.full * s.units
	cost: i32
	switch d.kind {
	case .Gift:    cost = s.pride / 5
	case .In_Kind: cost = s.base * s.units * s.reciprocity / 100
	case .Loan:
		cost = s.base * (s.units + d.extra) * s.honesty / 100
		if d.same do cost /= 2
		if d.term < BG_LOAN_TERM do cost += 1 + s.base / 5
	case .For_Coins:
		if s.coins < i64(d.sum) do return 0, false
		cost = d.sum * s.coin / 10
	case .Repay, .Use, .None:
		return 0, false
	}
	return gain - cost, true
}


/* What a repayment is worth to this side of a debt (NEGOTIATION.md decision
 * 16). To the lender: what comes back now, and the rest as far as it trusts
 * the debtor's word, less the longer it waits (four fifths for a day, half
 * for a week); less what giving it up is worth to it, half of the rest of a
 * debt agreed, a quarter of one in kind. To the debtor: its good name (what
 * is owed, by its honesty, or its reciprocity in kind, and half its pride)
 * less what is given now, and what it means to give later. False if it has
 * not so many to give now. */
@(private = "file")
debt_value :: proc(s: ^Deal_Side, d: Deal) -> (i32, bool) {
	if d.kind != .Repay do return 0, false
	now  := clamp(d.now, 0, s.units)
	rest := s.base * (s.units - now)
	if s.giving {
		if now > s.have do return 0, false
		word := s.honesty if s.explicit else s.reciprocity
		return (s.base * s.units - rest) * word / 100 + s.pride / 2 - s.full * now * s.pct / 100, true
	}
	kept  := (s.trust + BG_TRUST_LIMIT) * (80 if d.term <= BG_LOAN_SHORT else 50) / (2 * BG_TRUST_LIMIT)
	given := i32(50 if s.explicit else 25)
	return s.full * now + rest * (kept - given) / 100, true
}


/* The deals either side may propose: a gift, in kind, loans of a day or a
 * week with up to three more, of the very thing if it isn't used up, and
 * sales about its price. */
@(private = "file")
deal_candidates :: proc(s: ^Deal_Side) -> [dynamic]Deal {
	out := make([dynamic]Deal, context.temp_allocator)
	if s.demand {
		/* all of it now; or half, or none, and the rest in a day or a week */
		append(&out, Deal{kind = .Repay, now = s.units, term = BG_LOAN_SHORT})
		for term in ([2]i64{BG_LOAN_SHORT, BG_LOAN_TERM}) {
			if s.units > 1 do append(&out, Deal{kind = .Repay, now = s.units / 2, term = term})
			append(&out, Deal{kind = .Repay, term = term})
		}
		return out
	}
	append(&out, Deal{kind = .Gift}, Deal{kind = .In_Kind})
	for term in ([2]i64{BG_LOAN_SHORT, BG_LOAN_TERM}) {
		for extra: i32 = 0; extra <= 3; extra += 1 do append(&out, Deal{kind = .Loan, extra = extra, term = term})
		if !s.consumed do append(&out, Deal{kind = .Loan, same = true, term = term})
	}
	price := s.price if s.price > 0 else max(1, s.base * 10 / s.coin)
	for pct in ([7]i32{50, 75, 100, 125, 150, 200, 300}) {
		append(&out, Deal{kind = .For_Coins, sum = max(1, price * s.units * pct / 100)})
	}
	return out
}


/* The most any deal is worth to this side; false if none can be. */
@(private = "file")
deal_best :: proc(s: ^Deal_Side, cands: []Deal) -> (best: i32, ok: bool) {
	for d in cands {
		if v, can := deal_value(s, d); can && (!ok || v > best) do best, ok = v, true
	}
	return
}


/* Its patience, in rounds: one, and one more for every 25. */
@(private = "file")
deal_rounds :: proc(s: ^Deal_Side) -> i32 {
	return 1 + s.patience / 25
}


/* What a deal must be worth to it this round (NEGOTIATION.md decision 6):
 * from the best, toward nothing as the rounds go, slower the shrewder. */
@(private = "file")
deal_target :: proc(s: ^Deal_Side, best: i32, rounds: i32) -> i32 {
	p := deal_rounds(s)
	t := min(rounds, p)
	return max(best - best * t * (150 - s.shrewd) / (100 * p), 0)
}


/* Its offer this round: of the deals that meet its target, the one worth
 * least to it; false if none does. */
@(private = "file")
deal_propose :: proc(s: ^Deal_Side, cands: []Deal, rounds: i32) -> (Deal, bool) {
	best, ok := deal_best(s, cands)
	if !ok || best < 0 do return {}, false
	target := deal_target(s, best, rounds)
	chosen: Deal
	least:  i32
	found := false
	for d in cands {
		v, can := deal_value(s, d)
		if can && v >= target && (!found || v < least) do chosen, least, found = d, v, true
	}
	return chosen, found
}


/* One side's view: what it values the thing at (`thing`, the one it would
 * give, if it is the one asked; else what is wanted), its dispositions, and
 * its trust in the other. */
@(private = "file")
deal_side :: proc(self: ^Agency, m: ^Motivation, store: ^Knowledge_Store, giving: bool, what: ^tri.Node, thing: u32,
                  units: i32, other: u32, wanting: i32) -> Deal_Side {
	s: Deal_Side
	tc    := world_tri(self.world)
	arena := tri.arena_new()
	defer tri.arena_free(arena)
	agent := (^Agent)(world_record(self.world, world_kind_named(self.world, "Agent"), m.agent))
	desc  := what
	if giving && thing != 0 && knowledge_store_referent(store, thing) != nil {
		desc = tri.value(tc, ns_utf8(knowledge_store_describe_referent(store, thing)), arena, nil, 0)
	}
	s.giving   = giving
	s.units    = max(units, 1)
	s.base     = agency_worth_desc(self, desc, store, false)
	s.full     = agency_worth_desc(self, desc, store, true)
	s.price    = max(agency_pricing(self, desc, store, false), 0)
	s.trust    = knowledge_store_trust_in(store, other)
	s.consumed = is_type(tc, what, "#Food") || is_type(tc, what, "#Stack")
	s.pct      = 100
	s.coins    = -1
	s.coin     = agency_coin_worth(self, m, store)
	if agent != nil {
		s.pride, s.reciprocity, s.honesty = i32(agent.pride), i32(agent.reciprocity), i32(agent.honesty)
		s.shrewd, s.patience = i32(agent.shrewdness), i32(agent.patience)
	}
	if giving {
		/* it spares little of what it is short of: its price's curve over
		 * what it has of it at home, against the kind's plenty */
		if stock := agency_at_home(self, what, nil, store); stock >= 0 do s.pct = deal_spare_pct(self, desc, stock)
		/* kindness: its generosity, more for the need it believes the asker
		 * has, and its loyalty to the asker */
		need := wanting * (s.trust + BG_TRUST_LIMIT) / (2 * BG_TRUST_LIMIT)
		s.kindness = (i32(agent.generosity) if agent != nil else 0) * (20 + need) / 200 +
		             knowledge_store_loyalty_to(store, other) / 5
		/* it asks coins only of one it sees holding some, as many as that */
		s.coins = agency_coins_held_by(self, other, store)
	} else {
		s.coins = agency_coins_held_by(self, knowledge_store_self_referent(store), store)
	}
	return s
}


/* One side's view of a debt asked for back: the lender's, or the debtor's
 * (`giving`), who has so many like it in hand and in what is its own. */
@(private = "file")
debt_side :: proc(self: ^Agency, m: ^Motivation, store: ^Knowledge_Store, giving: bool, what: ^tri.Node, units: i32, other: u32,
                  explicit: bool) -> Deal_Side {
	s := deal_side(self, m, store, giving, what, 0, units, other, 0)
	s.demand, s.explicit = true, explicit
	if !giving do return s
	held := agency_held_like(self, what, store)
	kept := agency_kept_like(self, what, store)
	for thing in ([2]u32{held, kept}) do if thing != 0 do s.have += max(i32(agency_units_of(self, thing, store)), 1)
	return s
}


/* The coins the agent believes someone (itself, or another it sees) holds. */
@(private = "file")
agency_coins_held_by :: proc(self: ^Agency, who: u32, store: ^Knowledge_Store) -> i64 {
	result: tri.Match_Result
	tc    := world_tri(self.world)
	arena := tri.arena_new()
	defer tri.arena_free(arena)
	coin  := tri.value(tc, "#Stack & { unit: \"coin\" }", arena, nil, 0)
	total: i64
	for i: uint = 0; coin != nil && i < knowledge_store_count(store); i += 1 {
		r := knowledge_store_referent_at(store, i)
		if !r.present || r.form != .Held_By || r.container != who do continue
		d := tri.value(tc, ns_utf8(knowledge_store_describe_referent(store, r.id)), arena, nil, 0)
		/* so many as its mass makes, a count unseen */
		if d != nil && tri.match(tc, coin, d, &result) == .Entailed do total += agency_units_of(self, r.id, store)
	}
	return total
}


/* What a coin is worth to the agent, in tenths of a point (NEGOTIATION.md
 * decision 14): what it buys, a portion of food's value to it at ease over
 * the last price it knows for one (read on a board, else its own posted),
 * by the coins it believes are its own (in hand, at its belt, in what is
 * its household's) against plenty, on content/money/coins.tri's curve:
 * short of coins, each is worth more. Knowing no price, BG_COIN_TENTHS. */
agency_coin_worth :: proc(self: ^Agency, m: ^Motivation, store: ^Knowledge_Store) -> i32 {
	tc    := world_tri(self.world)
	unit:  cstring = nil
	coins: i32
	read:  i64
	for p in store.prices {
		if p.coins <= 0 || !is_type(tc, tri.pattern(tc, p.unit), "#Food") do continue
		if unit == nil || p.time > read || (p.time == read && p.coins < coins) do unit, coins, read = p.unit, p.coins, p.time
	}
	if unit == nil && m.postedUnit != nil && m.postedCoins > 0 && is_type(tc, tri.pattern(tc, m.postedUnit), "#Food") {
		unit, coins = m.postedUnit, m.postedCoins
	}
	if unit == nil do return BG_COIN_TENTHS
	tenths := agency_worth_desc(self, tri.pattern(tc, unit), store, false) * 10 / coins

	/* scarce or plenty: not knowing how many it has isn't having none */
	valued := tri.pattern(tc, "coin_worth")
	plenty := dint(tc, valued, "enough", 0)
	arena  := tri.arena_new()
	defer tri.arena_free(arena)
	coin   := tri.value(tc, "#Stack & { unit: \"coin\" }", arena, nil, 0)
	kept   := agency_at_home(self, coin, nil, store)
	_, had := agency_purse(self, store)
	pct: i32 = 100
	if plenty > 0 && (kept >= 0 || had > 0) {
		has := had + max(kept, 0) / agency_unit_mass(self, "coin")
		curve_at(tc, tri.at(tc, valued, "worth"), has * 100 / plenty, &pct)
	}
	return max(1, tenths * pct / 100)
}


/* What parting with some costs, as a percent of its value, by what it has
 * at home: the curve a seller's price follows (money/coins.tri's `asks`,
 * against `plenty`); 100 for what has no pricing. */
@(private = "file")
deal_spare_pct :: proc(self: ^Agency, description: ^tri.Node, stock: i64) -> i32 {
	result: tri.Match_Result
	pct: i32 = 100
	tc     := world_tri(self.world)
	family := tri.family_index(tc, "prices")
	for i: uint = 0; description != nil && family != nil && i < uint(tri.index_count(family)); i += 1 {
		pattern := tri.pattern(tc, cstring(tri.index_tag(family, i)))
		of      := tri.at(tc, pattern, "valued") if pattern != nil else nil
		if of == nil || tri.match(tc, of, description, &result) != .Entailed do continue
		plenty := dint(tc, pattern, "plenty", 0)
		if plenty > 0 && curve_at(tc, tri.at(tc, pattern, "asks"), stock * 100 / plenty, &pct) do return pct
	}
	return pct
}


/* --- what to ask for, and whom --------------------------------------------------------- */

/* What the goal's methods want in hand, in rank order: each slot whose
 * pattern holds it in the agent's hand, its place loosened to anywhere.
 * With `ends`, first what the goal's end itself has in hand (an axe); with
 * `kept`, not what a way parts with (a pack to put back), coins aside. */
@(private = "file")
agency_wants :: proc(self: ^Agency, m: ^Motivation, goal: cstring, ends := false, kept := false) -> [dynamic]string {
	methods: [32]cstring
	slot:    [64]u8
	printed: [4096]u8

	wants := make([dynamic]string, context.temp_allocator)
	tc    := world_tri(self.world)
	held  := tri.type_named(tc, "#Held")
	arena := tri.arena_new()
	defer tri.arena_free(arena)
	n := agency_methods_for_mind(self, goal, m, raw_data(methods[:]), len(methods))
	for i := -1 if ends else 0; i < int(n); i += 1 {
		pre   := tri.at(tc, tri.pattern(tc, methods[i]), "pre") if i >= 0 else tri.at(tc, tri.pattern(tc, goal), "done")
		match := tri.at(tc, pre, "match")
		for list := tri.at(tc, pre, "find"); list != nil; list = tri.at(tc, list, "rest") {
			if !dtext(tc, tri.at(tc, list, "first"), nil, slot[:]) do break
			p     := tri.at(tc, match, cstring(raw_data(slot[:])))
			place := tri.at(tc, p, "place") if p != nil else nil
			if place == nil || held == 0 || tri.subtype(tc, tri.node_type(place), held) == 0 do continue
			loose := tri.generalize(tc, p, "place", 64, arena)
			if loose == nil do continue
			if kept && i >= 0 && agency_parts_with(self, tri.at(tc, tri.pattern(tc, methods[i]), "steps"), cstring(raw_data(slot[:]))) &&
			   !is_type(tc, loose, "#Stack") {
				continue
			}
			tri.print(tc, loose, raw_data(printed[:]), size_of(printed))
			want := deal_sayable(dstr(printed[:]))
			seen := false
			for w in wants do if w == want do seen = true
			if !seen do append(&wants, want)
		}
	}
	return wants
}


/* Whether one of the steps puts what is bound to the slot out of the agent's
 * hands: the object of an operation whose moves take it anywhere but there. */
@(private = "file")
agency_parts_with :: proc(self: ^Agency, steps: ^tri.Node, slot: cstring) -> bool {
	object, op: [64]u8
	tc := world_tri(self.world)
	for list := steps; list != nil; list = tri.at(tc, list, "rest") {
		step := tri.at(tc, list, "first")
		if step == nil do break
		if !dtext(tc, step, "object", object[:]) || string(cstring(raw_data(object[:]))) != string(slot) do continue
		if !dtext(tc, step, "op", op[:]) do continue
		operation := tri.pattern(tc, cstring(raw_data(op[:])))
		item      := tri.at(tc, operation, "roles.item.id")
		for moves := tri.at(tc, operation, "moves"); moves != nil && item != nil; moves = tri.at(tc, moves, "rest") {
			move := tri.at(tc, moves, "first")
			if move == nil do break
			/* the item itself, as the operation ties the two with a tag */
			if tri.at(tc, move, "moved") == item && !is_type(tc, tri.at(tc, move, "into"), "#Held") do return true
		}
	}
	return false
}


/* A printed pattern as it can be said: a meet the content never named
 * prints as `glb[A,B]`, which reads back as nothing; its first part, `A`,
 * is the meet as written. */
@(private = "file")
deal_sayable :: proc(printed: string) -> string {
	b := strings.builder_make(context.temp_allocator)
	for i := 0; i < len(printed); {
		if strings.has_prefix(printed[i:], "glb[") {
			depth, j, first := 1, i + 4, -1
			for ; j < len(printed) && depth > 0; j += 1 {
				switch printed[j] {
				case '[', '(', '{': depth += 1
				case ']', ')', '}': depth -= 1
				case ',': if depth == 1 && first < 0 do first = j
				}
			}
			strings.write_string(&b, printed[i + 4:first if first >= 0 else j - 1])
			i = j
			continue
		}
		strings.write_byte(&b, printed[i])
		i += 1
	}
	return strings.to_string(b)
}


/* Whom to ask next: someone it believes here, a person, not asked for this
 * goal since it took the goal up; by its loyalty to them, then nearness. */
@(private = "file")
agency_whom_to_ask :: proc(self: ^Agency, m: ^Motivation, store: ^Knowledge_Store, me: ^Referent, top: ^Intention,
                           want: string) -> u32 {
	tc    := world_tri(self.world)
	arena := tri.arena_new()
	defer tri.arena_free(arena)
	like := tri.value(tc, ns_utf8(want), arena, nil, 0)
	best: ^Referent = nil
	bestLoyal, bestAt: i32
	bestHas := false
	for i: uint = 0; i < knowledge_store_count(store); i += 1 {
		r := knowledge_store_referent_at(store, i)
		/* on the ground, or known by sight and never seen (nowhere) */
		if r.id == me.id || (r.form != .On_Tile && r.form != .None) || !agency_is_a(self, r, "#Agent") || agency_is_a(self, r, "#Animal") {
			continue
		}
		asked := false
		for t in m.talks[:m.ntalks] do if t.asking && t.with == r.id && t.goal == top.goal && t.since >= top.adopted do asked = true
		if asked do continue
		/* those it believes live where it does (keep things in what is its
		 * own, or sleep by its bed: its household) have what it has, which
		 * is nothing */
		house := agency_house_of(self, store, r.id)
		if !r.present && house == nil do continue      /* nowhere it knows to find them */
		if house != nil && agency_lives_at(store, me.id, house) do continue
		/* kin first, by loyalty; those it believes have something like it,
		 * in hand or at their house; then the nearest, by their house */
		loyal := knowledge_store_loyalty_to(store, r.id)
		has   := agency_believes_has(self, store, r.id, house.id if house != nil else 0, like)
		where_ := house if house != nil else r
		at    := max(abs(where_.x - me.x), abs(where_.y - me.y)) + (0 if where_.level == me.level else 1000)
		better := best == nil || loyal > bestLoyal ||
		          (loyal == bestLoyal && (has && !bestHas || (has == bestHas && at < bestAt)))
		if better do best, bestLoyal, bestHas, bestAt = r, loyal, has, at
	}
	return best.id if best != nil else 0
}


/* Whether someone it could ask is by it, seen just now, and not asked
 * lately: a need's goal found impossible is weighed again for them
 * (wherever it meets them). */
agency_someone_to_ask :: proc(self: ^Agency, m: ^Motivation, store: ^Knowledge_Store) -> bool {
	now := world_time(self.world).ms
	me  := knowledge_store_referent(store, knowledge_store_self_referent(store))
	if me == nil do return false
	for i: uint = 0; i < knowledge_store_count(store); i += 1 {
		r := knowledge_store_referent_at(store, i)
		if !r.present || r.id == me.id || r.form != .On_Tile || now - r.seen > BG_ASK_FRESH do continue
		if !agency_is_a(self, r, "#Agent") || agency_is_a(self, r, "#Animal") do continue
		if house := agency_house_of(self, store, r.id); house != nil && agency_lives_at(store, me.id, house) do continue
		asked := false
		/* asked lately for anything (what it asked for is the way's subgoal,
		 * a meal, not the need) */
		for t in m.talks[:m.ntalks] do if t.asking && t.with == r.id && now - t.since < BG_NEED_RETRY do asked = true
		if !asked do return true
	}
	return false
}


/* Where someone lives, as the agent believes: where it has seen them keep
 * things (a #Habit finding: their larder, their woodpile); else a thing on
 * the ground it believes theirs (an #Owned finding: their bed, as everyone
 * knows, KNOWLEDGE.md decision 27); nil if neither. */
@(private = "file")
agency_house_of :: proc(self: ^Agency, store: ^Knowledge_Store, who: u32) -> ^Referent {
	if habit := knowledge_store_finding(store, "#Habit", who); habit != nil && habit.choice != 0 {
		if house := knowledge_store_referent(store, habit.choice); house != nil && house.form == .On_Tile do return house
	}
	for i: uint = 0; i < knowledge_store_finding_count(store); i += 1 {
		f := knowledge_store_finding_at(store, i)
		if f.choice != who || string(f.kind) != "#Owned" do continue
		if house := knowledge_store_referent(store, f.about); house != nil && house.present && house.form == .On_Tile do return house
	}
	return nil
}


/* Whether the agent lives where a thing is, as it believes: the thing is
 * its own, or its own of the same kind stands within BG_ASK_HOME of it
 * (a bed by its own: a household's). */
@(private = "file")
agency_lives_at :: proc(store: ^Knowledge_Store, me: u32, house: ^Referent) -> bool {
	for i: uint = 0; i < knowledge_store_finding_count(store); i += 1 {
		f := knowledge_store_finding_at(store, i)
		if f.choice != me || string(f.kind) != "#Owned" do continue
		if f.about == house.id do return true
		mine := knowledge_store_referent(store, f.about)
		if mine == nil || !mine.present || mine.form != .On_Tile || mine.level != house.level || mine.kind == nil || house.kind == nil ||
		   string(mine.kind) != string(house.kind) {
			continue
		}
		if max(abs(mine.x - house.x), abs(mine.y - house.y)) <= BG_ASK_HOME do return true
	}
	return false
}


/* Whether the agent believes someone has something like the description:
 * in their hands, or in their house. */
@(private = "file")
agency_believes_has :: proc(self: ^Agency, store: ^Knowledge_Store, who: u32, house: u32, like: ^tri.Node) -> bool {
	result: tri.Match_Result
	if like == nil do return false
	tc    := world_tri(self.world)
	arena := tri.arena_new()
	defer tri.arena_free(arena)
	for i: uint = 0; i < knowledge_store_count(store); i += 1 {
		r := knowledge_store_referent_at(store, i)
		if !r.present || !((r.form == .Held_By && r.container == who) || (house != 0 && r.form == .In && r.container == house)) do continue
		d := tri.value(tc, ns_utf8(knowledge_store_describe_referent(store, r.id)), arena, nil, 0)
		if d != nil && tri.match(tc, like, d, &result) == .Entailed do return true
	}
	return false
}


/* What the goal the agent is doing is worth: the topmost intention with a
 * worth, or that keeps a commitment (as weighing has it). */
@(private = "file")
agency_doing_worth :: proc(self: ^Agency, m: ^Motivation, store: ^Knowledge_Store) -> i32 {
	tc := world_tri(self.world)
	for k := m.nintentions - 1; k >= 0; k -= 1 {
		it := &m.intentions[k]
		if tri.at(tc, tri.pattern(tc, it.goal), "worth.first") == nil && it.commitment == 0 do continue
		parts := make([dynamic]string, context.temp_allocator)
		worth := agency_worth_of_goal(self, it.goal, raw_data(it.params[:]), it.nparams, store, &parts)
		if it.commitment > 0 && it.commitment <= m.ncommitments {
			worth += BG_DUTY + agency_urgency_of(self, &m.commitments[it.commitment - 1])
		}
		return worth
	}
	return 0
}


@(private = "file")
agency_add_talk :: proc(m: ^Motivation, t: Talk) {
	if m.ntalks >= BG_MAX_TALKS {
		/* the oldest that is over makes room */
		for i: i32 = 0; i < m.ntalks; i += 1 {
			if m.talks[i].state == .Open || m.talks[i].state == .Agreed || m.talks[i].state == .Waiting do continue
			copy(m.talks[i:m.ntalks - 1], m.talks[i + 1:m.ntalks])
			m.ntalks -= 1
			break
		}
	}
	grown_to(&m.talks, m.ntalks)^ = t
	m.ntalks += 1
}


/* A debt is never forgotten: repaid, or given up, it is dropped. */
@(private = "file")
agency_add_owed :: proc(m: ^Motivation, o: Owed) {
	grown_to(&m.owed, m.nowed)^ = o
	m.nowed += 1
}


@(private = "file")
agency_drop_owed :: proc(m: ^Motivation, k: i32) {
	copy(m.owed[k:m.nowed - 1], m.owed[k + 1:m.nowed])
	m.nowed -= 1
}


/* --- the asker -------------------------------------------------------------------------- */

/* Asking (NEGOTIATION.md decisions 1 to 3), when none of the goal's
 * methods holds: (true, true) when it acts or waits; (false, false) when
 * asking won't serve, and the goal is impossible for now. */
agency_ask :: proc(self: ^Agency, m: ^Motivation, top: ^Intention, store: ^Knowledge_Store, me: ^Referent) -> (bool, bool) {
	need: [32]u8

	tc  := world_tri(self.world)
	now := world_time(self.world).ms
	if tri.type_named(tc, "#Ask") == 0 || me == nil do return false, false
	/* agreed: it waits for it to be handed over, an hour at most */
	for &t in m.talks[:m.ntalks] {
		if !t.asking || t.goal != top.goal || t.state != .Agreed do continue
		/* agreed for the goal as it was before: met then (what was handed
		 * over eaten, say), it is over */
		if t.since < top.adopted {
			t.state = .Ended
			continue
		}
		/* handed over: it holds something like it, and goes on without asking */
		{
			arena := tri.arena_new()
			held := agency_held_like(self, tri.value(tc, t.what, arena, nil, 0), store)
			tri.arena_free(arena)
			if held != 0 {
				agency_note(self, m, fmt.tprintf("R%d handed it over: R%d", t.with, held))
				t.state = .Ended
				return false, false
			}
		}
		if now - t.since < BG_HANDOVER {
			if m.wake <= now || m.wake > now + 60000 do m.wake = now + 60000
			m.waiting = true
			return true, true
		}
		t.state = .Ended
		agency_note(self, m, fmt.tprintf("R%d never handed it over", t.with))
	}
	/* for a need (NEGOTIATION.md decision 2): the goal's, or one it serves;
	 * a duty asks only the household it is done for (decision 15) */
	pressing := false
	duty: i32 = 0
	for k := m.nintentions - 1; k >= 0 && !pressing; k -= 1 {
		pressing = dtext(tc, tri.pattern(tc, m.intentions[k].goal), "pressed.need", need[:])
		duty = m.intentions[k].commitment
		if duty != 0 do break      /* a duty, between it and any need below */
	}
	if !pressing {
		if duty <= 0 || duty > m.ncommitments do return false, false
		return agency_ask_household(self, m, top, &m.commitments[duty - 1], store, me)
	}
	agent := (^Agent)(world_record(self.world, world_kind_named(self.world, "Agent"), m.agent))
	worth := agency_doing_worth(self, m, store)
	cost  := BG_ASK_COST + (i32(agent.pride) if agent != nil else 0) / 2
	if worth <= cost do return false, false
	wants := agency_wants(self, m, top.goal)
	if len(wants) == 0 do return false, false
	/* the one that had nothing like the last, for the next; else someone new */
	pick: u32 = 0
	want: i32 = 0
	asked := 0
	for &t in m.talks[:m.ntalks] {
		if !t.asking || t.goal != top.goal || t.since < top.adopted do continue
		asked += 1
		if pick == 0 && t.state == .None_Like && int(t.want) + 1 < len(wants) {
			pick, want = t.with, t.want + 1
			t.state = .Ended
		}
	}
	/* the one it waits for at their house, an hour at most: two waiting at
	 * each other's houses would wait for good */
	waited: ^Talk = nil
	for &t in m.talks[:m.ntalks] {
		if !t.asking || t.goal != top.goal || t.state != .Waiting do continue
		if t.since < top.adopted {
			t.state = .Ended
		} else if now - t.since >= BG_ASK_WAITS {
			t.state = .Ended
			agency_note(self, m, fmt.tprintf("R%d never came home", t.with))
		} else if pick == 0 {
			pick, want, waited = t.with, t.want, &t
		}
	}
	if pick == 0 {
		if asked >= BG_ASK_PEOPLE do return false, false
		pick = agency_whom_to_ask(self, m, store, me, top, wants[0])
		if pick == 0 do return false, false
	}
	r := knowledge_store_referent(store, pick)
	if r == nil do return false, false
	title: [64]u8
	goal_title(tc, top.goal, title[:])
	why := fmt.tprintf("asking R%d for %s", pick, dstr(title[:]))
	if !in_reach(me, r) {
		/* seen just now, it goes to them, wherever they are; else to their
		 * house (where it has seen them keep things), and waits there for
		 * them to come home */
		home := agency_house_of(self, store, pick)
		if home == nil || (r.present && now - r.seen <= BG_ASK_FRESH) {
			agency_walk(self, m, why, me, r, store, 1)
			return true, true
		}
		if !in_reach(me, home) {
			agency_walk(self, m, fmt.tprintf("%s, at R%d's", why, pick), me, home, store, 1)
			return true, true
		}
		if waited == nil {
			agency_note(self, m, fmt.tprintf("%s: waiting at R%d's for R%d to come home", why, pick, pick))
			agency_add_talk(m, Talk{with = pick, asking = true, state = .Waiting, goal = top.goal,
			                        what = world_intern(self.world, ns_utf8(wants[want])), units = 1, want = want, since = now})
		}
		if m.wake <= now || m.wake > now + BG_ASK_WAIT do m.wake = now + BG_ASK_WAIT
		m.waiting = true
		return true, true
	}
	if waited != nil do waited.state = .Ended       /* come home: asked now */
	arena := tri.arena_new()
	defer tri.arena_free(arena)
	what := tri.value(tc, ns_utf8(wants[want]), arena, nil, 0)
	s    := deal_side(self, m, store, false, what, 0, 1, pick, 0)
	cands := deal_candidates(&s)
	opening, ok := deal_propose(&s, cands[:], 0)
	if !ok do return false, false
	/* the need it is for: the goal's, or what it serves's below */
	wanting: i32 = 0
	for k := m.nintentions - 1; k >= 0 && wanting == 0 && (k == m.nintentions - 1 || m.intentions[k + 1].commitment == 0); k -= 1 {
		if dtext(tc, tri.pattern(tc, m.intentions[k].goal), "pressed.need", need[:]) {
			wanting = knowledge_store_feels(store, cstring(raw_data(need[:])))
		}
	}
	agency_note(self, m, fmt.tprintf("asking is worth %+d, against %+d: asking R%d, %s", worth, cost, pick, deal_name(opening)))
	content := fmt.tprintf("#Ask & {{ what: %s, howMany: 1, deal: %s, wanting: %d }}", wants[want], deal_text(opening), wanting)
	if !agency_act(self, m, why, store, "say", pick, 0, 0, ns_utf8(content)) {
		/* it couldn't say it (its voice busy): tried, so it asks someone
		 * else, not the same again and again at once */
		agency_add_talk(m, Talk{with = pick, asking = true, state = .Ended, goal = top.goal,
		                        what = world_intern(self.world, ns_utf8(wants[want])), units = 1, want = want, since = now})
		return false, false
	}
	agency_add_talk(m, Talk{with = pick, asking = true, state = .Open, goal = top.goal, what = world_intern(self.world, ns_utf8(wants[want])),
	                        units = 1, wanting = wanting, rounds = 1, want = want, last = opening, since = now})
	m.awaiting   = pick
	m.awaitSince = now
	m.awaitUntil = now + BG_DEAL_WAIT
	return true, true
}


/* Whether what a pattern describes is used up, so given by quantity, never
 * lent: food, and stacks (coins, fuel). */
@(private = "file")
agency_used_up :: proc(self: ^Agency, what: cstring) -> bool {
	tc    := world_tri(self.world)
	arena := tri.arena_new()
	defer tri.arena_free(arena)
	like := tri.value(tc, what, arena, nil, 0)
	return is_type(tc, like, "#Food") || is_type(tc, like, "#Stack")
}


/* Whether a duty is done for the agent's household: one of its routines'
 * (content/agency.tri's `dutyTo`), not what it owes another (a promise, a
 * debt, a deal, its employer's task) nor an instinct. */
@(private = "file")
agency_household_duty :: proc(c: ^Commitment) -> bool {
	switch string(c.source) {
	case "home", "work", "market": return true
	}
	return false
}


/* Whether the agent believes someone lives where it does: its household. */
@(private = "file")
agency_of_household :: proc(self: ^Agency, store: ^Knowledge_Store, who: u32) -> bool {
	house := agency_house_of(self, store, who)
	return house != nil && agency_lives_at(store, knowledge_store_self_referent(store), house)
}


/* A duty no way of the agent's own serves (NEGOTIATION.md decision 15): it
 * asks those the duty is done for, its household, for the use of a means of
 * it: what the goal, or a way of it, wants in hand and doesn't use up (an
 * axe), or coins to buy with. First who it believes holds one; else, one
 * it believes nowhere, whoever it has just seen; the nearest. Nobody twice
 * for the same thing within BG_NEED_RETRY. */
@(private = "file")
agency_ask_household :: proc(self: ^Agency, m: ^Motivation, top: ^Intention, duty: ^Commitment, store: ^Knowledge_Store,
                             me: ^Referent) -> (bool, bool) {
	result: tri.Match_Result
	title:  [64]u8

	tc  := world_tri(self.world)
	now := world_time(self.world).ms
	if !agency_household_duty(duty) || duty.until <= now || tri.type_named(tc, "#Use") == 0 do return false, false

	arena := tri.arena_new()
	defer tri.arena_free(arena)
	coin   := tri.value(tc, "#Stack & { unit: \"coin\" }", arena, nil, 0)
	best:  ^Referent = nil
	bestHas := false
	bestAt:  i32
	bestWant := 0
	bestKind: cstring
	/* the end of the duty itself is what it is to bring about, not a means */
	wants := agency_wants(self, m, top.goal, ends = top.goal != duty.goal, kept = true)
	for want, w in wants {
		like := tri.value(tc, ns_utf8(want), arena, nil, 0)
		if like == nil do continue
		if (is_type(tc, like, "#Food") || is_type(tc, like, "#Stack")) && tri.match(tc, coin, like, &result) != .Entailed do continue
		if agency_held_like(self, like, store) != 0 do continue      /* it isn't for want of one that it is stuck */
		somewhere := false
		for i: uint = 0; i < knowledge_store_count(store) && !somewhere; i += 1 {
			r := knowledge_store_referent_at(store, i)
			somewhere = r.present && agency_referent_is_of(self, r, like)
		}
		for i: uint = 0; i < knowledge_store_count(store); i += 1 {
			r := knowledge_store_referent_at(store, i)
			if !r.present || r.id == me.id || r.form != .On_Tile || !agency_is_a(self, r, "#Agent") || agency_is_a(self, r, "#Animal") do continue
			has := agency_believes_has(self, store, r.id, 0, like)
			if !has && (somewhere || now - r.seen > BG_ASK_FRESH) do continue
			if !agency_of_household(self, store, r.id) do continue
			before := false
			for t in m.talks[:m.ntalks] {
				if t.asking && t.with == r.id && now - t.since < BG_NEED_RETRY && string(t.what) == want do before = true
			}
			if before do continue
			at := max(abs(r.x - me.x), abs(r.y - me.y)) + (0 if r.level == me.level else 1000)
			if best == nil || (has && !bestHas) || (has == bestHas && at < bestAt) {
				best, bestHas, bestAt, bestWant = r, has, at, w
				bestKind = tri.type_name(tc, tri.node_type(like))
			}
		}
		if best != nil do break      /* what the first way wants, before the next's */
	}
	if best == nil do return false, false

	goal_title(tc, top.goal, title[:])
	why := fmt.tprintf("asking R%d for %s", best.id, dstr(title[:]))
	if !in_reach(me, best) {
		agency_walk(self, m, why, me, best, store, 1)
		return true, true
	}
	want := wants[bestWant]
	agency_note(self, m, fmt.tprintf("its household's duty: asking R%d for the use of a thing: %s", best.id, bestKind))
	talk := Talk{with = best.id, asking = true, state = .Open, goal = top.goal, what = world_intern(self.world, ns_utf8(want)),
	             units = 1, want = i32(bestWant), rounds = 1, last = Deal{kind = .Use, term = duty.until - now}, since = now}
	content := fmt.tprintf("#Ask & {{ what: %s, howMany: 1, deal: #Use & {{ towards: \"%s\", term: %dms }} }}", want, duty.goal,
	                       duty.until - now)
	if !agency_act(self, m, why, store, "say", best.id, 0, 0, ns_utf8(content)) {
		talk.state = .Ended      /* its voice busy: tried, not again at once */
		agency_add_talk(m, talk)
		return false, false
	}
	agency_add_talk(m, talk)
	m.awaiting   = best.id
	m.awaitSince = now
	m.awaitUntil = now + BG_DEAL_WAIT
	return true, true
}


/* Whether what the agent is doing is done with a thing: bound to a slot of
 * a goal it has taken up, or like what the goal or a way of it, or a goal a
 * way has it achieve first, wants in hand (an axe, to fell with). */
@(private = "file")
agency_uses :: proc(self: ^Agency, m: ^Motivation, store: ^Knowledge_Store, thing: u32) -> bool {
	methods: [32]cstring
	subgoal: [64]u8
	result:  tri.Match_Result

	tc    := world_tri(self.world)
	arena := tri.arena_new()
	defer tri.arena_free(arena)
	about := tri.value(tc, ns_utf8(knowledge_store_describe_referent(store, thing)), arena, nil, 0)
	wanted := proc(self: ^Agency, wants: []string, about: ^tri.Node, arena: ^tri.Arena, result: ^tri.Match_Result) -> bool {
		tc := world_tri(self.world)
		for want in wants {
			like := tri.value(tc, ns_utf8(want), arena, nil, 0)
			if like != nil && about != nil && tri.match(tc, like, about, result) == .Entailed do return true
		}
		return false
	}
	for &it in m.intentions[:m.nintentions] {
		for p in it.params[:it.nparams] do if p.referent == thing do return true
		if wanted(self, agency_wants(self, m, it.goal, ends = true)[:], about, arena, &result) do return true
		n := agency_methods_for_mind(self, it.goal, m, raw_data(methods[:]), len(methods))
		if it.following < 0 || uint(it.following) >= n do continue
		for steps := tri.at(tc, tri.pattern(tc, methods[it.following]), "steps"); steps != nil; steps = tri.at(tc, steps, "rest") {
			step := tri.at(tc, steps, "first")
			if step == nil do break
			if !dtext(tc, step, "subgoal", subgoal[:]) do continue
			if wanted(self, agency_wants(self, m, world_intern(self.world, cstring(raw_data(subgoal[:]))), ends = true)[:], about, arena, &result) {
				return true
			}
		}
	}
	return false
}


/* Asked for the use of a thing for a duty (NEGOTIATION.md decision 15), by
 * one of its household: weighed by what the duty is worth to it, against
 * what it is itself doing with the thing; agreed or refused, no haggling. */
@(private = "file")
agency_use_asked :: proc(self: ^Agency, m: ^Motivation, store: ^Knowledge_Store, asker: u32, said: ^tri.Node, what: string, thing: u32) {
	towards: [64]u8

	tc   := world_tri(self.world)
	deal := deal_of(tc, tri.at(tc, said, "deal"))
	refused := ""
	if !agency_of_household(self, store, asker) {
		refused = "no duty of its household's"
	} else {
		parts := make([dynamic]string, context.temp_allocator)
		worth := i32(BG_DUTY)
		if dtext(tc, tri.at(tc, said, "deal"), "towards", towards[:]) && towards[0] != 0 {
			worth += agency_worth_of_goal(self, world_intern(self.world, cstring(raw_data(towards[:]))), nil, 0, store, &parts)
		}
		/* its own use of it: what it is doing, if that is with the thing */
		cost := agency_doing_worth(self, m, store) if agency_uses(self, m, store, thing) else 0
		if worth <= cost {
			refused = fmt.tprintf("the duty is worth %+d to it, its own use of it %+d", worth, cost)
		} else {
			agency_note(self, m, fmt.tprintf("asked by R%d for the use of R%d: the duty is worth %+d to it, against %+d: agreed", asker, thing,
			                                 worth, cost))
		}
	}
	if refused != "" {
		agency_note(self, m, fmt.tprintf("asked by R%d for the use of R%d: %s: refused", asker, thing, refused))
		agency_act(self, m, "answering", store, "say", asker, 0, 0, ns_utf8(fmt.tprintf("#Refuse & {{ what: %s }}", what)))
		return
	}
	/* the very thing; of what is used up, all of it (coins: the household's) */
	units := i32(1)
	if agency_used_up(self, ns_utf8(what)) do units = max(i32(agency_units_of(self, thing, store)), 1)
	t := Talk{with = asker, state = .Agreed, what = world_intern(self.world, ns_utf8(what)), units = units, last = deal,
	          since = world_time(self.world).ms}
	content := fmt.tprintf("#Agree & {{ what: %s, howMany: %d, deal: %s }}", what, min(units, 100), deal_text(deal))
	if !agency_act(self, m, "answering", store, "say", asker, 0, 0, ns_utf8(content)) do return
	agency_add_talk(m, t)
	agency_agreed(self, m, store, &t)
}


/* An answer to an ask or an offer of the agent's (true if it was one): on
 * an offer, it agrees, offers again, or walks away. */
agency_deal_answer :: proc(self: ^Agency, m: ^Motivation, content: cstring, from: u32, store: ^Knowledge_Store) -> bool {
	tc := world_tri(self.world)
	if tri.type_named(tc, "#Ask") == 0 || content == nil do return false
	t: ^Talk = nil
	for &u in m.talks[:m.ntalks] do if u.asking && u.with == from && u.state == .Open do t = &u
	if t == nil do return false
	arena := tri.arena_new()
	defer tri.arena_free(arena)
	said := tri.value(tc, content, arena, nil, 0)
	switch {
	case is_type(tc, said, "#HaveNone"):
		t.state = .None_Like
		return true
	case is_type(tc, said, "#Agree"):
		t.state = .Agreed
		t.last  = deal_of(tc, tri.at(tc, said, "deal"))
		agency_agreed(self, m, store, t)
		return true
	case is_type(tc, said, "#Offer"):
		offer := deal_of(tc, tri.at(tc, said, "deal"))
		what  := tri.value(tc, t.what, arena, nil, 0)
		s     := deal_side(self, m, store, false, what, 0, t.units, from, 0)
		if t.demand do s = debt_side(self, m, store, false, what, t.units, from, agency_debt_explicit(m, .Credit, from))
		agency_haggle(self, m, store, t, &s, offer)
		return true
	case is_type(tc, said, "#Refuse"), is_type(tc, said, "#WontSay"), is_type(tc, said, "#DontKnow"), is_type(tc, said, "#Ask"):
		/* refused; or, asked for something itself, no answer to its own */
		t.state = .Ended
		if t.demand && is_type(tc, said, "#Refuse") do agency_debt_refused(self, m, store, from)
		return true
	}
	return false
}


/* The other answered nothing in time. */
agency_deal_unanswered :: proc(self: ^Agency, m: ^Motivation, from: u32) {
	for &t in m.talks[:m.ntalks] do if t.asking && t.with == from && t.state == .Open do t.state = .Ended
}


/* A round (NEGOTIATION.md decision 6), for either side: the other's deal
 * agreed to if it meets this side's target; else, patience spent, walked
 * away from; else another offered. */
@(private = "file")
agency_haggle :: proc(self: ^Agency, m: ^Motivation, store: ^Knowledge_Store, t: ^Talk, s: ^Deal_Side, offer: Deal) {
	now   := world_time(self.world).ms
	cands := deal_candidates(s)
	best, ok := deal_best(s, cands[:])
	v, can := deal_value(s, offer)
	target := deal_target(s, best, t.rounds)
	why := "haggling" if t.asking else "answering"
	what := string(t.what)
	t.last = offer
	if !ok || best < 0 {
		agency_note(self, m, fmt.tprintf("R%d offers %s: no deal is worth it", t.with, deal_name(offer)))
		agency_act(self, m, why, store, "say", t.with, 0, 0, ns_utf8(fmt.tprintf("#Refuse & {{ what: %s }}", what)))
		t.state = .Ended
		if t.demand do agency_debt_refused(self, m, store, t.with)
		return
	}
	if can && v >= target && v >= 0 {
		agency_note(self, m, fmt.tprintf("R%d offers %s, worth %+d to it, against %+d: agreed", t.with, deal_name(offer), v, target))
		content := fmt.tprintf("#Agree & {{ what: %s, howMany: %d, deal: %s }}", what, t.units, deal_text(offer))
		if agency_act(self, m, why, store, "say", t.with, 0, 0, ns_utf8(content)) {
			t.state = .Agreed
			t.since = now
			agency_agreed(self, m, store, t)
		} else {
			t.state = .Ended
		}
		return
	}
	if t.rounds > deal_rounds(s) {
		agency_note(self, m, fmt.tprintf("R%d offers %s, worth %+d to it, against %+d: its patience spent, it walks away", t.with,
		                                 deal_name(offer), v, target))
		agency_act(self, m, why, store, "say", t.with, 0, 0, ns_utf8(fmt.tprintf("#Refuse & {{ what: %s }}", what)))
		t.state = .Ended
		if t.demand do agency_debt_refused(self, m, store, t.with)
		return
	}
	counter, found := deal_propose(s, cands[:], t.rounds)
	if !found {
		agency_act(self, m, why, store, "say", t.with, 0, 0, ns_utf8(fmt.tprintf("#Refuse & {{ what: %s }}", what)))
		t.state = .Ended
		if t.demand do agency_debt_refused(self, m, store, t.with)
		return
	}
	cv, _ := deal_value(s, counter)
	agency_note(self, m, fmt.tprintf("R%d offers %s, worth %+d to it, against %+d: it offers %s (%+d)", t.with, deal_name(offer), v,
	                                 target, deal_name(counter), cv))
	content := fmt.tprintf("#Offer & {{ what: %s, howMany: %d, deal: %s }}", what, t.units, deal_text(counter))
	if !agency_act(self, m, why, store, "say", t.with, 0, 0, ns_utf8(content)) {
		t.state = .Ended
		return
	}
	t.rounds += 1
	t.last    = counter
	if t.asking {
		m.awaiting   = t.with
		m.awaitSince = now
		m.awaitUntil = now + BG_DEAL_WAIT
	}
}


/* A deal agreed (NEGOTIATION.md decisions 7 and 8): the one asked will hand
 * it over, and holds what it is owed; the asker owes it, and takes up
 * repaying it, or is grateful for a gift. */
@(private = "file")
agency_agreed :: proc(self: ^Agency, m: ^Motivation, store: ^Knowledge_Store, t: ^Talk) {
	now   := world_time(self.world).ms
	d     := t.last
	if d.kind == .Repay {
		agency_debt_renewed(self, m, store, t)
		return
	}
	agent := (^Agent)(world_record(self.world, world_kind_named(self.world, "Agent"), m.agent))
	owed  := Owed{other = t.with, what = t.what, units = t.units + (d.extra if d.kind == .Loan else 0), since = now,
	              explicit = d.kind == .Loan || d.kind == .For_Coins}
	switch d.kind {
	case .Gift, .Repay, .Use, .None:
	case .In_Kind:   owed.due = now + BG_IN_KIND
	case .Loan:      owed.due = now + d.term
	case .For_Coins:
		owed.due   = now + BG_HANDOVER
		owed.what  = world_intern(self.world, "#Stack & { unit: \"coin\" }")
		owed.units = d.sum
	}
	if !t.asking {
		/* lent, the very thing, till the term is over; what is used up is
		 * given, by quantity (decision 10) */
		lent := (d.kind == .Loan && d.same) || (d.kind == .Use && !agency_used_up(self, t.what))
		agency_add_owed(m, Owed{kind = .Hand_Over, other = t.with, what = t.what, units = t.units, since = now, due = now + BG_HANDOVER,
		                        back = now + max(d.term, 1) if lent else 0})
		agency_commit_to(self, m, "lent_out" if lent else "handed_over", now, now + BG_HANDOVER, t.with)
		if d.kind != .Gift && d.kind != .Use && d.kind != .None {
			owed.kind = .Credit
			agency_add_owed(m, owed)
		}
		return
	}
	if d.kind == .Use do return      /* for a duty done for both: nothing owed */
	if d.kind == .Gift {
		/* gratitude, as its reciprocity has it */
		knowledge_store_adjust_trust_in(store, t.with, (i32(agent.reciprocity) if agent != nil else 0) / 10)
		return
	}
	owed.kind = .Debt
	agency_add_owed(m, owed)
	/* it takes up repaying: a loan or a sale as agreed, if honest enough to;
	 * in kind, within a fortnight, if disposed to return kindness */
	switch d.kind {
	case .In_Kind:
		if agent != nil && agent.reciprocity >= 50 do agency_commit_to(self, m, "repaid_in_kind", now + 86400000, owed.due, t.with)
	case .Loan:
		if agent != nil && agent.honesty >= 30 do agency_commit_to(self, m, "repaid_in_kind", owed.due - d.term / BG_LOAN_DUE, owed.due, t.with)
	case .For_Coins:
		agency_commit_to(self, m, "repaid_in_kind", now, owed.due, t.with)
	case .Gift, .Repay, .Use, .None:
	}
}


@(private = "file")
agency_commit_to :: proc(self: ^Agency, m: ^Motivation, goal: cstring, from: i64, until: i64, to: u32) {
	if !agency_undertake_goal_from_until_source(self, m.agent, goal, from, until, "deal") do return
	c := &m.commitments[m.ncommitments - 1]
	c.params[0].slot     = world_intern(self.world, "to")
	c.params[0].referent = to
	c.nparams            = 1
}


/* --- a debt past its date --------------------------------------------------------------- */

/* The first debt of the kind with `other`, or nil. */
@(private = "file")
agency_debt_with :: proc(m: ^Motivation, kind: Owed_Kind, other: u32) -> ^Owed {
	for &o in m.owed[:m.nowed] do if o.kind == kind && o.other == other do return &o
	return nil
}

@(private = "file")
agency_debt_explicit :: proc(m: ^Motivation, kind: Owed_Kind, other: u32) -> bool {
	o := agency_debt_with(m, kind, other)
	return o != nil && o.explicit
}


/* The commitments to do something about `to` are over: asked for back, or
 * told. */
@(private = "file")
agency_settle_to :: proc(m: ^Motivation, goal: string, to: u32) {
	for &c in m.commitments[:m.ncommitments] do if string(c.goal) == goal && c.nparams > 0 && c.params[0].referent == to do c.settled = true
}


/* A debt asked for back, and agreed on (NEGOTIATION.md decision 16): so many
 * now, within the hour, the rest by its new term: two debts for the one, the
 * sooner first, on both sides; and the debtor takes up repaying them. */
@(private = "file")
agency_debt_renewed :: proc(self: ^Agency, m: ^Motivation, store: ^Knowledge_Store, t: ^Talk) {
	now  := world_time(self.world).ms
	kind := Owed_Kind.Credit if t.asking else Owed_Kind.Debt
	o    := agency_debt_with(m, kind, t.with)
	if t.asking do agency_settle_to(m, "asked_back", t.with)
	t.state = .Ended      /* nothing is to be handed the asker for it to wait on */
	if o == nil do return
	all  := o^
	part := clamp(t.last.now, 0, all.units)
	all.stage, all.since, all.explicit = .Running, now, true
	soon, later := all, all
	soon.units,  soon.due  = part, now + BG_HANDOVER
	later.units, later.due = all.units - part, now + max(t.last.term, 1)
	o^ = soon if part > 0 else later
	if part > 0 && later.units > 0 do agency_add_owed(m, later)
	if t.asking do return
	if part > 0 do agency_commit_to(self, m, "repaid_in_kind", now, soon.due, t.with)
	if later.units > 0 do agency_commit_to(self, m, "repaid_in_kind", later.due - max(t.last.term, 1) / BG_LOAN_DUE, later.due, t.with)
}


/* Refused, by either: the lender gives the debt up, and will tell those it
 * is loyal to, its kin first among them, for two days, as it finds them; the
 * debtor owes it no more, as it has it. */
@(private = "file")
agency_debt_refused :: proc(self: ^Agency, m: ^Motivation, store: ^Knowledge_Store, other: u32) {
	now := world_time(self.world).ms
	for k: i32 = 0; k < m.nowed; k += 1 {
		o := &m.owed[k]
		if o.other != other || o.stage != .Late do continue
		if o.kind == .Debt {
			agency_note(self, m, fmt.tprintf("it won't repay R%d", other))
			agency_drop_owed(m, k)
			return
		}
		if o.kind != .Credit do continue
		agency_note(self, m, fmt.tprintf("R%d won't repay it: it gives it up, and will tell of it", other))
		o.stage, o.due = .Refused, now + BG_WARNING
		agency_settle_to(m, "asked_back", other)
		for i: uint = 0; i < knowledge_store_count(store); i += 1 {
			r := knowledge_store_referent_at(store, i)
			if r.id == other || r.id == knowledge_store_self_referent(store) || knowledge_store_loyalty_to(store, r.id) <= 0 ||
			   !agency_is_a(self, r, "#Agent") {
				continue
			}
			before := m.ncommitments
			agency_commit_to(self, m, "debt_told", now, now + BG_WARNING, r.id)
			if m.ncommitments == before do continue
			c := &m.commitments[m.ncommitments - 1]
			c.params[1] = {world_intern(self.world, "of"), other}
			c.nparams   = 2
		}
		return
	}
}


/* Toward someone it means to speak to: "" once it walks or waits; `here` if
 * they are in reach; else why it can't. */
@(private = "file")
agency_find_to_speak :: proc(self: ^Agency, m: ^Motivation, store: ^Knowledge_Store, me: ^Referent, to: u32, title: string) -> (here: bool, why: string) {
	r := knowledge_store_referent(store, to)
	if r == nil do return false, "it knows nobody to speak to"
	if r.present && in_reach(me, r) do return true, ""
	home := agency_house_of(self, store, to)
	if r.present && (home == nil || world_time(self.world).ms - r.seen <= BG_ASK_FRESH) {
		agency_walk(self, m, title, me, r, store, 1)
		return false, ""
	}
	if home == nil do return false, fmt.tprintf("it doesn't know where R%d is", to)
	if in_reach(me, home) do return false, fmt.tprintf("R%d isn't at home", to)
	agency_walk(self, m, title, me, home, store, 1)
	return false, ""
}


/* The `#AskBack` step (NEGOTIATION.md decision 16): to the one that owes it
 * a debt past its date (`to`), and asks for it back: a demand, haggled as
 * any deal is. "" once it acts; else why it can't. */
agency_ask_back :: proc(self: ^Agency, m: ^Motivation, store: ^Knowledge_Store, me: ^Referent, title: string, b: [^]Slot_Binding,
                        n: i32) -> string {
	now := world_time(self.world).ms
	to  := dbound(b, n, "to")
	o   := agency_debt_with(m, .Credit, to)
	if o == nil || o.stage != .Late {
		agency_settle_to(m, "asked_back", to)
		return "nothing is owed it"
	}
	for t in m.talks[:m.ntalks] do if t.demand && t.asking && t.with == to && now - t.since < BG_NEED_RETRY do return "it asked not long ago"
	here, why := agency_find_to_speak(self, m, store, me, to, title)
	if !here do return why
	tc    := world_tri(self.world)
	arena := tri.arena_new()
	defer tri.arena_free(arena)
	s     := debt_side(self, m, store, false, tri.value(tc, o.what, arena, nil, 0), o.units, to, o.explicit)
	cands := deal_candidates(&s)
	opening, ok := deal_propose(&s, cands[:], 0)
	if !ok do return "nothing it could have back is worth it"
	content := fmt.tprintf("#Demand & {{ what: %s, howMany: %d, deal: %s }}", o.what, min(o.units, 100), deal_text(opening))
	if !agency_act(self, m, title, store, "say", to, 0, 0, ns_utf8(content)) do return "it couldn't ask"
	agency_note(self, m, fmt.tprintf("asking R%d for it back: %s", to, deal_name(opening)))
	agency_add_talk(m, Talk{with = to, asking = true, state = .Open, what = o.what, units = o.units, rounds = 1, last = opening, since = now,
	                        demand = true})
	m.awaiting   = to
	m.awaitSince = now
	m.awaitUntil = now + BG_DEAL_WAIT
	return ""
}


/* The `#TellUnpaid` step (NEGOTIATION.md decision 16): to one it is loyal to
 * (`to`), and tells them of the one that never repaid it (`of`). */
agency_tell_unpaid :: proc(self: ^Agency, m: ^Motivation, store: ^Knowledge_Store, me: ^Referent, title: string, b: [^]Slot_Binding,
                           n: i32) -> string {
	to, of := dbound(b, n, "to"), dbound(b, n, "of")
	/* said, it is done once the saying has completed */
	for c in m.commitments[:m.ncommitments] {
		if string(c.goal) == "debt_told" && c.settled && c.nparams > 1 && c.params[0].referent == to && c.params[1].referent == of do return ""
	}
	o := agency_debt_with(m, .Credit, of)
	for &c in m.owed[:m.nowed] do if c.kind == .Credit && c.other == of && c.stage == .Refused do o = &c
	if o == nil || o.stage != .Refused do return "nothing to tell of"
	here, why := agency_find_to_speak(self, m, store, me, to, title)
	if !here do return why
	content := fmt.tprintf("#NeverRepaid & {{ what: %s, holder: %s, agreed: %v, when: %dms, attribution: #Saw & {{ sure: 30 }} }}", o.what,
	                       knowledge_store_describe_looks(store, of), o.explicit, world_time(self.world).ms)
	if !agency_act(self, m, title, store, "say", to, 0, 0, ns_utf8(content)) do return "it couldn't say it"
	for &c in m.commitments[:m.ncommitments] {
		if string(c.goal) == "debt_told" && c.nparams > 1 && c.params[0].referent == to && c.params[1].referent == of do c.settled = true
	}
	return ""
}


/* --- the one asked ---------------------------------------------------------------------- */

Deal_Heard :: enum {
	Not_Mine,
	Done,
	Later,
}

/* Something said to the agent in a negotiation (NEGOTIATION.md decisions
 * 4 to 8): an ask or an offer it answers, as agency's social generator has
 * it worth answering at all (`worth`, its trust in the asker and its
 * helpfulness, less what it is busy with); an agreement; a refusal; a debt
 * repaid. */
agency_deal_heard :: proc(self: ^Agency, m: ^Motivation, q: ^Question, said: ^tri.Node, store: ^Knowledge_Store, worth: i32,
                          busy: i32) -> Deal_Heard {
	tc := world_tri(self.world)
	if tri.type_named(tc, "#Ask") == 0 || said == nil do return .Not_Mine
	t: ^Talk = nil
	for &u in m.talks[:m.ntalks] {
		/* an answer to its own asking: its waiting takes it (agency_deal_answer) */
		if u.asking && u.with == q.asker && (u.state == .Open || u.state == .Agreed) && !is_type(tc, said, "#Repaid") do return .Done
		if !u.asking && u.with == q.asker && u.state == .Open do t = &u
	}
	printed: [4096]u8
	tri.print(tc, tri.at(tc, said, "what"), raw_data(printed[:]), size_of(printed))
	what := deal_sayable(dstr(printed[:]))
	switch {
	case is_type(tc, said, "#Repaid"):
		for k: i32 = 0; k < m.nowed; k += 1 {
			if m.owed[k].kind != .Credit || m.owed[k].other != q.asker do continue
			agency_note(self, m, fmt.tprintf("R%d repaid it", q.asker))
			knowledge_store_adjust_trust_in(store, q.asker, BG_REPAID)
			agency_drop_owed(m, k)
			break
		}
		return .Done
	case is_type(tc, said, "#Refuse"):
		if t != nil {
			t.state = .Ended
			if t.demand do agency_debt_refused(self, m, store, q.asker)
		}
		return .Done
	case is_type(tc, said, "#Demand"), t != nil && t.demand && is_type(tc, said, "#Offer"):
		/* a debt of its own asked for back: answered, whoever asks */
		o := agency_debt_with(m, .Debt, q.asker)
		if o == nil {
			agency_note(self, m, fmt.tprintf("asked by R%d for something back: it owes it nothing", q.asker))
			agency_act(self, m, "answering", store, "say", q.asker, 0, 0, ns_utf8(fmt.tprintf("#Refuse & {{ what: %s }}", what)))
			return .Done
		}
		o.stage = .Late
		if t == nil {
			agency_add_talk(m, Talk{with = q.asker, state = .Open, what = o.what, units = o.units, since = world_time(self.world).ms, demand = true})
			t = &m.talks[m.ntalks - 1]
		}
		arena := tri.arena_new()
		defer tri.arena_free(arena)
		s := debt_side(self, m, store, true, tri.value(tc, o.what, arena, nil, 0), o.units, q.asker, o.explicit)
		agency_haggle(self, m, store, t, &s, deal_of(tc, tri.at(tc, said, "deal")))
		return .Done
	case is_type(tc, said, "#Agree"):
		if t == nil do return .Done
		t.last  = deal_of(tc, tri.at(tc, said, "deal"))
		t.state = .Agreed
		t.since = world_time(self.world).ms
		agency_note(self, m, fmt.tprintf("R%d agrees: %s", q.asker, deal_name(t.last)))
		agency_agreed(self, m, store, t)
		return .Done
	case is_type(tc, said, "#Ask"), is_type(tc, said, "#Offer"):
		using_ := is_type(tc, tri.at(tc, said, "deal"), "#Use")      /* a duty's, worth hearing whoever it is trusts */
		worth  := 1 if using_ else worth
		if worth <= 0 && worth + busy > 0 do return .Later
		if worth <= 0 {
			agency_note(self, m, fmt.tprintf("asked by R%d: worth %+d, it won't", q.asker, worth))
			agency_act(self, m, "answering", store, "say", q.asker, 0, 0, ns_utf8(fmt.tprintf("#Refuse & {{ what: %s }}", what)))
			if t != nil do t.state = .Ended
			return .Done
		}
		arena := tri.arena_new()
		defer tri.arena_free(arena)
		like  := tri.value(tc, ns_utf8(what), arena, nil, 0)
		thing := agency_held_like(self, like, store)
		/* from what is its own, only at home: its larder near (help comes
		 * when it is home) */
		if thing == 0 do thing = agency_kept_like(self, like, store, BG_ASK_HOME)
		if thing == 0 {
			agency_note(self, m, fmt.tprintf("asked by R%d for something it hasn't", q.asker))
			agency_act(self, m, "answering", store, "say", q.asker, 0, 0, ns_utf8(fmt.tprintf("#HaveNone & {{ what: %s }}", what)))
			if t != nil do t.state = .Ended
			return .Done
		}
		if using_ {
			agency_use_asked(self, m, store, q.asker, said, what, thing)
			return .Done
		}
		units := i32(dint(tc, said, "howMany", 1))
		if t == nil {
			if !is_type(tc, said, "#Ask") do return .Done
			agency_add_talk(m, Talk{with = q.asker, state = .Open, what = world_intern(self.world, ns_utf8(what)), units = units,
			                        wanting = i32(dint(tc, said, "wanting", 0)), since = world_time(self.world).ms})
			t = &m.talks[m.ntalks - 1]
		}
		s := deal_side(self, m, store, true, like, thing, units, q.asker, t.wanting)
		agency_haggle(self, m, store, t, &s, deal_of(tc, tri.at(tc, said, "deal")))
		return .Done
	}
	return .Not_Mine
}


/* Something like the description in a container the agent knows is its
 * own (its larder, its coffer), or 0; with `near`, a container no further
 * than that many tiles away. */
@(private = "file")
agency_kept_like :: proc(self: ^Agency, what: ^tri.Node, store: ^Knowledge_Store, near: i32 = 0) -> u32 {
	result: tri.Match_Result
	tc    := world_tri(self.world)
	me    := knowledge_store_self_referent(store)
	self_ := knowledge_store_referent(store, me)
	arena := tri.arena_new()
	defer tri.arena_free(arena)
	for i: uint = 0; what != nil && i < knowledge_store_count(store); i += 1 {
		r := knowledge_store_referent_at(store, i)
		if !r.present || r.form != .In do continue
		owned := knowledge_store_finding(store, "#Owned", r.container)
		if owned == nil || owned.choice != me do continue
		if near > 0 && self_ != nil {
			c := knowledge_store_referent(store, r.container)
			if c == nil || c.form != .On_Tile || max(abs(c.x - self_.x), abs(c.y - self_.y)) > near || c.level != self_.level do continue
		}
		d := tri.value(tc, ns_utf8(knowledge_store_describe_referent(store, r.id)), arena, nil, 0)
		if d != nil && tri.match(tc, what, d, &result) == .Entailed do return r.id
	}
	return 0
}


/* --- handing over, and repaying --------------------------------------------------------- */

/* The `#HandOver` step: to whom the commitment binds (`to`), what is owed
 * them (handed over as agreed, or repaid): from its hands, so many split
 * off; else fetched from its own containers first. A loan of the very
 * thing (`lent_out`) is lent, not given; repaying, what was lent to it
 * goes back first. "" once it acts; else why it can't. */
agency_hand_over :: proc(self: ^Agency, m: ^Motivation, store: ^Knowledge_Store, me: ^Referent, title: string, b: [^]Slot_Binding,
                         n: i32) -> string {
	tc   := world_tri(self.world)
	to   := dbound(b, n, "to")
	goal := m.intentions[m.nintentions - 1].goal
	kind := Owed_Kind.Debt if string(goal) == "repaid_in_kind" else Owed_Kind.Hand_Over
	op   := cstring("lend") if string(goal) == "lent_out" else cstring("give_some")
	k: i32 = -1
	for i: i32 = 0; i < m.nowed && k < 0; i += 1 do if m.owed[i].kind == kind && m.owed[i].other == to do k = i
	if to == 0 || k < 0 {
		/* handed over just now: done once the giving has completed */
		adopted := m.intentions[m.nintentions - 1].adopted
		if agency_activity(self, op, m.agent, "running", adopted) != NO_ENTITY ||
		   agency_activity(self, op, m.agent, "starting", adopted) != NO_ENTITY {
			return ""
		}
		return fmt.tprintf("nothing is owed R%d", to)
	}
	o := &m.owed[k]
	r := knowledge_store_referent(store, to)
	if r == nil || !r.present do return fmt.tprintf("it doesn't know where R%d is", to)
	/* given: said so, and it is settled */
	if o.units <= 0 {
		agency_act(self, m, title, store, "say", to, 0, 0, ns_utf8(fmt.tprintf("#Repaid & {{ what: %s }}", o.what)))
		agency_drop_owed(m, k)
		top := &m.intentions[0]
		if top.commitment > 0 && top.commitment <= m.ncommitments do m.commitments[top.commitment - 1].settled = true
		return ""
	}
	arena := tri.arena_new()
	defer tri.arena_free(arena)
	what := tri.value(tc, o.what, arena, nil, 0)
	held := agency_held_like(self, what, store, true) if kind == .Debt else 0
	if held == 0 do held = agency_held_like(self, what, store)
	if held != 0 {
		if !in_reach(me, r) {
			agency_walk(self, m, title, me, r, store, 1)
			return ""
		}
		have := i32(agency_units_of(self, held, store))
		if have <= 0 do have = 1
		give := min(have, o.units)
		if agency_again(self, m, op, held, to) do return fmt.tprintf("%s R%d again, to no end", op, held)
		/* lent, it is lent whole, till it is to be back */
		amount := i64(give)
		if op == "lend" {
			amount = max(o.back - world_time(self.world).ms, 1)
			give = o.units
		}
		if !agency_act(self, m, title, store, op, held, to, amount, nil) do return "it couldn't hand it over"
		o.units -= give
		if o.units <= 0 && kind == .Hand_Over do agency_drop_owed(m, k)
		return ""
	}
	kept := agency_kept_like(self, what, store)
	if kept == 0 do return "it has nothing like it"
	/* in kind, only what it can spare */
	if kind == .Debt && !o.explicit {
		each := agency_units_of(self, kept, store)
		stock := agency_at_home(self, what, nil, store)
		mass := i64(0)
		if kr := knowledge_store_referent(store, kept); kr != nil {
			d := tri.value(tc, ns_utf8(knowledge_store_describe_referent(store, kept)), arena, nil, 0)
			mass = dint(tc, d, "mass", 0) / max(each, 1)
		}
		if mass > 0 && stock < mass * i64(o.units) * BG_SPARE do return "it can't spare it yet"
	}
	c := knowledge_store_referent(store, knowledge_store_referent(store, kept).container)
	if c != nil && !in_reach(me, c) {
		agency_walk(self, m, title, me, c, store, 1)
		return ""
	}
	if agency_again(self, m, "take_some", kept, 0) do return fmt.tprintf("take_some R%d again, to no end", kept)
	if !agency_act(self, m, title, store, "take_some", kept, 0, i64(o.units), nil) do return "it couldn't take it"
	return ""
}


/* Each decision: what is owed past its date (NEGOTIATION.md decision 8),
 * and negotiations long over. */
agency_deals_tick :: proc(self: ^Agency, m: ^Motivation, store: ^Knowledge_Store) {
	now := world_time(self.world).ms
	for k: i32 = 0; k < m.nowed; {
		o := &m.owed[k]
		if o.due == 0 || now <= o.due {
			k += 1
			continue
		}
		switch o.kind {
		case .Credit:
			switch o.stage {
			case .Running:
				wronged := i32(BG_WRONGED) if o.explicit else i32(BG_WRONGED) / 2
				agency_note(self, m, fmt.tprintf("R%d owes it still: it trusts R%d less", o.other, o.other))
				knowledge_store_adjust_trust_in(store, o.other, -wronged)
				/* and asks for it back, within a week */
				o.stage, o.due = .Late, now + BG_RECALL
				other := o.other
				agency_settle_to(m, "asked_back", other)
				agency_commit_to(self, m, "asked_back", now, now + BG_RECALL, other)
				k += 1
				continue
			case .Late:
				agency_debt_refused(self, m, store, o.other)      /* never had back: given up, and told of */
				k += 1
				continue
			case .Refused:
			}
		case .Debt:
			/* it is asked for it, or, in time, never */
			if o.stage == .Running {
				agency_note(self, m, fmt.tprintf("it never repaid R%d", o.other))
				o.stage, o.due = .Late, now + BG_RECALL + BG_WARNING
				k += 1
				continue
			}
		case .Hand_Over:
		}
		agency_drop_owed(m, k)
	}
	for k: i32 = 0; k < m.ntalks; {
		t := &m.talks[k]
		if (t.state == .Open && now - t.since > BG_HANDOVER) || (t.state == .Agreed && !t.asking && now - t.since > BG_HANDOVER) {
			t.state = .Ended
		}
		if t.state != .Open && t.state != .Agreed && now - t.since > 86400000 {
			copy(m.talks[k:m.ntalks - 1], m.talks[k + 1:m.ntalks])
			m.ntalks -= 1
			continue
		}
		k += 1
	}
}


/* --- saved -------------------------------------------------------------------------------- */

agency_deals_saved :: proc(m: ^Motivation, lines: ^[dynamic]string) {
	for t in m.talks[:m.ntalks] {
		append(lines, fmt.tprintf("talk %d %d %d %d %s %d %d %d %d %d %d %d %d %d %d %d %d %s", m.agent, t.with, 1 if t.asking else 0,
		                          int(t.state), encode_word(t.goal if t.goal != nil else ""), t.units, t.wanting, t.rounds, t.want,
		                          t.since, int(t.last.kind), 1 if t.last.same else 0, t.last.extra, t.last.term, t.last.sum,
		                          t.last.now, 1 if t.demand else 0, encode_word(t.what)))
	}
	for o in m.owed[:m.nowed] {
		append(lines, fmt.tprintf("owed %d %d %d %d %d %d %d %d %d %s", m.agent, int(o.kind), o.other, o.units, 1 if o.explicit else 0,
		                          o.due, o.since, o.back, int(o.stage), encode_word(o.what)))
	}
}


/* A line of a save from before a debt was asked back (decision 16) is two
 * words shorter, and says neither: a debt running, nothing demanded. */
agency_deals_restore :: proc(self: ^Agency, words: []string) -> bool {
	if (len(words) == 19 || len(words) == 17) && words[0] == "talk" {
		m := agency_mind_of(self, Entity_ID(ns_long_long_value(words[1])))
		goal := decode_word(ns_utf8(words[5]))
		what := decode_word(ns_utf8(words[len(words) - 1]))
		grown_to(&m.talks, m.ntalks)^ = Talk{with = u32(ns_long_long_value(words[2])), asking = ns_int_value(words[3]) != 0,
		                         state = Talk_State(ns_int_value(words[4])),
		                         goal = world_intern(self.world, goal) if len(string(goal)) > 0 else nil,
		                         units = ns_int_value(words[6]), wanting = ns_int_value(words[7]), rounds = ns_int_value(words[8]),
		                         want = ns_int_value(words[9]), since = ns_long_long_value(words[10]),
		                         last = Deal{kind = Deal_Kind(ns_int_value(words[11])), same = ns_int_value(words[12]) != 0,
		                                     extra = ns_int_value(words[13]), term = ns_long_long_value(words[14]),
		                                     sum = ns_int_value(words[15]), now = ns_int_value(words[16]) if len(words) == 19 else 0},
		                         demand = len(words) == 19 && ns_int_value(words[17]) != 0,
		                         what = world_intern(self.world, what)}
		m.ntalks += 1
		free(rawptr(goal))
		free(rawptr(what))
		return true
	}
	if (len(words) == 11 || len(words) == 9) && words[0] == "owed" {
		m := agency_mind_of(self, Entity_ID(ns_long_long_value(words[1])))
		what := decode_word(ns_utf8(words[len(words) - 1]))
		grown_to(&m.owed, m.nowed)^ = Owed{kind = Owed_Kind(ns_int_value(words[2])), other = u32(ns_long_long_value(words[3])),
		                       units = ns_int_value(words[4]), explicit = ns_int_value(words[5]) != 0,
		                       due = ns_long_long_value(words[6]), since = ns_long_long_value(words[7]),
		                       back = ns_long_long_value(words[8]) if len(words) == 11 else 0,
		                       stage = Owed_Stage(ns_int_value(words[9])) if len(words) == 11 else .Running,
		                       what = world_intern(self.world, what)}
		m.nowed += 1
		free(rawptr(what))
		return true
	}
	return false
}
