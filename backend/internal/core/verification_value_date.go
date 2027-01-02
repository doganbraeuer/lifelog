package core

import (
	"regexp"
	"slices"
	"strings"
	"time"
)

// daysOf returns where reading r shows the date, also as a list prints it: "09.03." or
// "9. März" without the year, if it is the year of this line (yearAt).
func (c *valueCheck) daysOf(r *valueReading, date string) []match {
	days, ok := r.days[date]
	if !ok {
		days = append(r.findDate(date), c.shortDays(r, date)...)
		days = sortedUnique(days)
		r.days[date] = days
	}
	return days
}

func (c *valueCheck) shortDays(r *valueReading, date string) []match {
	day, err := time.Parse(time.DateOnly, date)
	if err != nil {
		return nil
	}
	var all []match
	for t := range r.tokens {
		// The point at the end tells 09.03. from the number 09.03.
		if text := strings.TrimRight(r.printedAt(t), ",;:|"); text == day.Format("02.01.") || text == day.Format("2.1.") {
			all = append(all, match{t, t})
		}
	}
	for _, month := range monthNames[day.Month()-1] {
		for _, d := range []string{day.Format("2"), day.Format("02")} {
			all = append(all, r.find(normalizeKey(d+". "+month))...)
		}
	}
	return slices.DeleteFunc(all, func(m match) bool {
		return r.yearBehind(m) || c.yearAt(r, m.first) != day.Format("2006")
	})
}

func (d *document) printedAt(t int) string { return d.words[d.tokens[t].word].Text }

var (
	yearAlone = regexp.MustCompile(`^(?:19|20)\d\d$`)
	twoYears  = regexp.MustCompile(`^(?:19|20)\d\d[/–-](?:(?:19|20)?\d\d)$`) // "2025/26"
	yearWord  = regexp.MustCompile(`^(?:\d\d)?\d\d$`)
)

// yearBehind: does the date m go on with its year: "9. März 2025", "09.03. 25"?
func (d *document) yearBehind(m match) bool {
	n := m.last + 1
	return n < len(d.tokens) && yearWord.MatchString(d.tokens[n].key) && d.sameCell(m.last, n)
}

// yearAt is the year of a date without one at token t: the year that the nearest line
// above shows by itself ("Infusionspass 2026"), or else the one of the document date.
// "" if that line shows two. A full date above, such as a date of birth, says nothing.
func (c *valueCheck) yearAt(r *valueReading, t int) string {
	at, page := r.words[r.tokens[t].word].Box, r.page(t)
	for _, o := range append([]*valueReading{r}, c.readings...) { // one can have misread it
		for l := len(o.lines) - 1; l >= 0; l-- {
			first := o.lines[l][0]
			if o == r && l >= r.lineOf[t] || o.page(first) > page ||
				o != r && o.page(first) == page && o.words[o.tokens[first].word].Box.Y+at.H/2 > at.Y {
				continue
			}
			switch years := c.yearsIn(o, l); len(years) {
			case 0:
			case 1:
				return years[0]
			default:
				return ""
			}
		}
	}
	if c.entry.DocumentDate != nil && len(*c.entry.DocumentDate) >= 4 {
		return (*c.entry.DocumentDate)[:4]
	}
	return ""
}

// yearsIn returns the years that line l shows by themselves: not in a full date, no
// number with a unit and no value of the entry.
func (c *valueCheck) yearsIn(r *valueReading, l int) []string {
	var years []string
	for t := r.lines[l][0]; t <= r.lines[l][1]; t++ {
		text := strings.Trim(r.printedAt(t), edgePunctuation)
		if twoYears.MatchString(text) {
			years = append(years, text[:4], text)
			continue
		}
		if !yearAlone.MatchString(text) || slices.Contains(years, text) || c.unitBehind(r, match{t, t}) ||
			slices.ContainsFunc(c.entry.Facts, func(f Fact) bool { return normalizeKey(f.Value) == text }) {
			continue
		}
		if t-2 >= r.lines[l][0] && dayNumber.MatchString(r.tokens[t-2].key) && (isMonth(r.tokens[t-1].key) || dayNumber.MatchString(r.tokens[t-1].key)) ||
			t > r.lines[l][0] && dayAndMonth.MatchString(r.printedAt(t-1)) {
			continue // "9. März 2026", "9. 3. 2026", "09.03. 2026"
		}
		years = append(years, text)
	}
	return years
}

var (
	dayNumber   = regexp.MustCompile(`^\d{1,2}$`)
	dayAndMonth = regexp.MustCompile(`^\d{1,2}\.\d{1,2}\.$`)
)

func isMonth(key string) bool {
	return slices.ContainsFunc(monthNames[:], func(names []string) bool {
		return slices.ContainsFunc(names, func(n string) bool { return normalizeKey(n) == key })
	})
}

// MissOwnDate: the value is found, but not with its own date (FactMissReasons).
const MissOwnDate = "own date not with the value"

// keepsDay: does a person vouch for the own date of the fact? Then it is not searched,
// like the value a person typed: the status says whether value and unit were found.
func keepsDay(e Entry, f Fact) bool {
	return f.Date == nil || isAdded(e, f.ID) || slices.ContainsFunc(e.Corrections, func(c Correction) bool {
		return c.Field == "facts."+f.ID+".date"
	})
}

// repeatsDocument: is the own date of the fact the date of the document? A model often
// writes that one to every value, so it says no more than none.
func repeatsDocument(e Entry, f Fact) bool {
	return f.Date != nil && e.DocumentDate != nil && *f.Date == *e.DocumentDate
}

// findByName is findInReadings for a fact that can have its own date: that has to stand
// somewhere in the document, and above the value if that stands in a column per day.
func (d *document) findByName(e Entry, f Fact, days func() *valueCheck) (by *document, all []match, reason string) {
	by, all, reason = d.findInReadings(f, corrected(e, "facts."+f.ID))
	if len(all) > 0 && !keepsDay(e, f) && !days().showsDay(f, by, all) {
		return d, nil, MissOwnDate
	}
	return by, all, reason
}

func (c *valueCheck) showsDay(f Fact, by *document, all []match) bool {
	if own, titled := c.ownColumn(f, by, all); titled {
		return own
	}
	return repeatsDocument(c.entry, f) || slices.ContainsFunc(c.readings, func(r *valueReading) bool {
		return len(c.daysOf(r, *f.Date)) > 0
	})
}

// ownDayHolds: do more readings show the value with its own date than with another one?
// For the date of the document it is enough that none shows another one.
func (c *valueCheck) ownDayHolds(f Fact) bool {
	if keepsDay(c.entry, f) {
		return true
	}
	yes, no := 0, 0
	for _, r := range c.readings {
		if places := c.ownPlaces(r, f).own; len(places) > 0 {
			own, other := c.dayOf(r, f, places[0])
			if own {
				yes++
			} else if other {
				no++
			}
		}
	}
	return yes > no || no == 0 && repeatsDocument(c.entry, f)
}

// dayOf: does the value at place p stand with its own date, or with another one? The
// dates of its line count, then the one above its column (dayAbove), and without any the
// nearest line above that has one: a title.
// Not if the table prints the dates in its lines: then the one above is that of another
// row, and the own one was not read. Against the date of the document speaks above the
// value only a line that is nothing but a date.
func (c *valueCheck) dayOf(r *valueReading, f Fact, p place) (own, other bool) {
	days := c.daysOf(r, *f.Date)
	// in: what the dates of line l say that count.
	in := func(l int, counts func(m match) bool) (own, other bool) {
		if slices.ContainsFunc(days, func(m match) bool { return r.lineOf[m.first] == l && counts(m) }) {
			return true, false
		}
		for _, t := range r.dates(l) {
			other = other || counts(match{t, t})
		}
		return false, other
	}
	lost := false // its line shows a day, but that of another row
	for _, m := range p.parts() {
		for _, l := range r.rowLines(r.lineOf[m.first]) {
			if own, other = in(l, func(day match) bool {
				outside := !slices.ContainsFunc(p.runs, func(m match) bool { return m.first <= day.first && day.first <= m.last })
				lost = lost || outside
				return outside && r.sameRow(m, l, r, day)
			}); own || other {
				return own, other
			}
		}
	}
	line := r.lineOf[p.value.first]
	for _, o := range c.readings {
		if o == r {
			continue
		}
		if l, ok := r.sameLineIn(o, line); ok && slices.ContainsFunc(c.daysOf(o, *f.Date), func(m match) bool {
			return slices.Contains(o.rowLines(l), o.lineOf[m.first]) && (o.lineOf[m.first] != l || r.sameRow(p.value, line, o, m))
		}) {
			return true, false
		}
	}
	if day := c.dayAbove(r, f, p.value); day.titled {
		own = day.is(c, *f.Date)
		return own, !own
	}
	if lost || c.inRows(f) && c.datesInLines(r) {
		return false, false
	}
	for l := line - 1; l >= 0; l-- {
		if own, other = in(l, func(match) bool { return true }); own || other && (!repeatsDocument(c.entry, f) || r.onlyDate(l)) {
			return own, other
		}
	}
	return false, false
}

// onlyDate: is line l nothing but a date, with its weekday or without? Then it is the
// title of what stands below.
func (r *valueReading) onlyDate(l int) bool {
	for t := r.lines[l][0]; t <= r.lines[l][1]; t++ {
		key := r.tokens[t].key
		if !r.isDate(t) && !dayNumber.MatchString(key) && !yearWord.MatchString(key) && !isWeekday(key) {
			return false
		}
	}
	return true
}

// isWeekday: "Montag" or "Mo".
func isWeekday(key string) bool {
	return slices.ContainsFunc(weekdayNames[:], func(name string) bool {
		name = strings.ToLower(name)
		return key == name || key == name[:2]
	})
}

// datesInLines: does a line show a value of a row beside the date of that row?
func (c *valueCheck) datesInLines(r *valueReading) bool {
	for _, details := range c.detailsOf(r).lines {
		for _, x := range details {
			if x.fact == "" && slices.ContainsFunc(details, func(o rowDetail) bool { return o.row == x.row && o.fact != "" }) {
				return true
			}
		}
	}
	return false
}

var fullDate = regexp.MustCompile(`^(\d{1,2}\.\d{1,2}\.(\d\d|\d{4})?|\d{4}-\d\d-\d\d|\d{1,2}[/-]\d{1,2}[/-]\d{4})$`)

// dates returns the tokens of line l that are dates (isDate).
func (r *valueReading) dates(l int) []int {
	dates, ok := r.datesOf[l]
	if !ok {
		for t := r.lines[l][0]; t <= r.lines[l][1]; t++ {
			if r.isDate(t) {
				dates = append(dates, t)
			}
		}
		if r.datesOf == nil {
			r.datesOf = map[int][]int{}
		}
		r.datesOf[l] = dates
	}
	return dates
}

// isDate: does a date stand at token t, whichever it is?
func (d *document) isDate(t int) bool {
	return fullDate.MatchString(strings.Trim(d.printedAt(t), ",;:|()")) ||
		isMonth(d.tokens[t].key) && t > 0 && dayNumber.MatchString(d.tokens[t-1].key) && d.tokensOnSameLine(t-1, t)
}
