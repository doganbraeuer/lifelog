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
