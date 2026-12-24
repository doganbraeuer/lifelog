package core

import (
	"encoding/json"
	"errors"
	"strings"
	"testing"
	"time"
)

// details.reason of every routine rule (docs/API.md 3.18, 3.20, 3.21,
// 3.26): one case per row of the tables, so the app can rely on them.

const reasonBase = `{"name": "Vitamin D", "schedule": {"frequency": "daily", "interval": 1, "times": ["08:00"]}, "startDate": "2026-11-23"}`

// body parses reasonBase and applies set (field → JSON value, "-" deletes).
// A key "schedule" replaces the whole schedule.
func reasonBody(t *testing.T, set map[string]string) map[string]any {
	t.Helper()
	var b map[string]any
	if err := json.Unmarshal([]byte(reasonBase), &b); err != nil {
		t.Fatal(err)
	}
	for k, v := range set {
		if v == "-" {
			delete(b, k)
			continue
		}
		var x any
		if err := json.Unmarshal([]byte(v), &x); err != nil {
			t.Fatalf("%s: %v", k, err)
		}
		b[k] = x
	}
	return b
}

type wantReason struct {
	field    string
	reason   FieldReason
	min, max int // 0: none
}

func checkReason(t *testing.T, err error, w wantReason) {
	t.Helper()
	var re *RoutineError
	if !errors.As(err, &re) {
		t.Fatalf("err = %v, want a RoutineError", err)
	}
	if re.Field != w.field || re.Reason != w.reason {
		t.Errorf("field %q reason %q, want %q %q", re.Field, re.Reason, w.field, w.reason)
	}
	if got := deref0(re.Min); got != w.min {
		t.Errorf("min %d, want %d", got, w.min)
	}
	if got := deref0(re.Max); got != w.max {
		t.Errorf("max %d, want %d", got, w.max)
	}
	if re.Message == "" {
		t.Error("German message missing")
	}
}

func deref0(p *int) int {
	if p == nil {
		return 0
	}
	return *p
}

func TestRoutineReasons_Create(t *testing.T) {
	hourly := func(extra string) string {
		return `{"frequency": "hourly", "interval": 1, "windowStart": "08:00", "windowEnd": "20:00"` + extra + `}`
	}
	weekly := func(days string) string {
		return `{"frequency": "weekly", "interval": 1, "times": ["08:00"]` + days + `}`
	}
	daily := func(extra string) string { return `{"frequency": "daily"` + extra + `}` }
	times25 := make([]string, 25)
	for i := range times25 {
		times25[i] = `"` + time.Date(0, 1, 1, i%24, i/24, 0, 0, time.UTC).Format("15:04") + `"`
	}
	tests := []struct {
		name string
		set  map[string]string
		want wantReason
	}{
		{"unknown field", map[string]string{"color": `"red"`}, wantReason{"color", FieldReasonUnknownField, 0, 0}},
		{"unknown schedule field", map[string]string{"schedule": daily(`, "interval": 1, "times": ["08:00"], "every": 2`)}, wantReason{"schedule.every", FieldReasonUnknownField, 0, 0}},
		{"module type", map[string]string{"module": `5`}, wantReason{"module", FieldReasonWrongType, 0, 0}},
		{"module unknown", map[string]string{"module": `"garden"`}, wantReason{"module", FieldReasonUnknownValue, 0, 0}},
		{"name missing", map[string]string{"name": "-"}, wantReason{"name", FieldReasonRequired, 0, 0}},
		{"name blank", map[string]string{"name": `"   "`}, wantReason{"name", FieldReasonRequired, 0, 0}},
		{"name type", map[string]string{"name": `5`}, wantReason{"name", FieldReasonWrongType, 0, 0}},
		{"name long", map[string]string{"name": `"` + strings.Repeat("x", 61) + `"`}, wantReason{"name", FieldReasonTooLong, 0, 60}},
		{"name control", map[string]string{"name": `"a\tb"`}, wantReason{"name", FieldReasonControlCharacters, 0, 0}},
		{"amount type", map[string]string{"amount": `"2"`}, wantReason{"amount", FieldReasonWrongType, 0, 0}},
		{"amount zero", map[string]string{"amount": `0`}, wantReason{"amount", FieldReasonOutOfRange, 0, 100000}},
		{"amount big", map[string]string{"amount": `100001`}, wantReason{"amount", FieldReasonOutOfRange, 0, 100000}},
		{"unit type", map[string]string{"amount": `1`, "unit": `5`}, wantReason{"unit", FieldReasonWrongType, 0, 0}},
		{"unit long", map[string]string{"amount": `1`, "unit": `"` + strings.Repeat("x", 21) + `"`}, wantReason{"unit", FieldReasonTooLong, 0, 20}},
		{"unit control", map[string]string{"amount": `1`, "unit": `"m\ng"`}, wantReason{"unit", FieldReasonControlCharacters, 0, 0}},
		{"unit without amount", map[string]string{"unit": `"mg"`}, wantReason{"unit", FieldReasonRequiresAmount, 0, 0}},
		{"schedule missing", map[string]string{"schedule": "-"}, wantReason{"schedule", FieldReasonRequired, 0, 0}},
		{"schedule type", map[string]string{"schedule": `"daily"`}, wantReason{"schedule", FieldReasonWrongType, 0, 0}},
		{"frequency missing", map[string]string{"schedule": `{"interval": 1}`}, wantReason{"schedule.frequency", FieldReasonRequired, 0, 0}},
		{"frequency type", map[string]string{"schedule": `{"frequency": 1}`}, wantReason{"schedule.frequency", FieldReasonWrongType, 0, 0}},
		{"frequency unknown", map[string]string{"schedule": `{"frequency": "monthly"}`}, wantReason{"schedule.frequency", FieldReasonUnknownValue, 0, 0}},
		{"field of another frequency", map[string]string{"schedule": hourly(`, "times": ["08:00"]`)}, wantReason{"schedule.times", FieldReasonNotAllowed, 0, 0}},
		{"interval missing", map[string]string{"schedule": daily(`, "times": ["08:00"]`)}, wantReason{"schedule.interval", FieldReasonRequired, 0, 0}},
		{"interval fraction", map[string]string{"schedule": daily(`, "interval": 1.5, "times": ["08:00"]`)}, wantReason{"schedule.interval", FieldReasonWrongType, 0, 0}},
		{"interval type", map[string]string{"schedule": daily(`, "interval": "1", "times": ["08:00"]`)}, wantReason{"schedule.interval", FieldReasonWrongType, 0, 0}},
		{"interval range", map[string]string{"schedule": daily(`, "interval": 0, "times": ["08:00"]`)}, wantReason{"schedule.interval", FieldReasonOutOfRange, 1, 365}},
		{"window missing", map[string]string{"schedule": `{"frequency": "hourly", "interval": 1, "windowEnd": "20:00"}`}, wantReason{"schedule.windowStart", FieldReasonRequired, 0, 0}},
		{"window type", map[string]string{"schedule": `{"frequency": "hourly", "interval": 1, "windowStart": 8, "windowEnd": "20:00"}`}, wantReason{"schedule.windowStart", FieldReasonWrongType, 0, 0}},
		{"window format", map[string]string{"schedule": `{"frequency": "hourly", "interval": 1, "windowStart": "8 Uhr", "windowEnd": "20:00"}`}, wantReason{"schedule.windowStart", FieldReasonInvalidFormat, 0, 0}},
		{"window order", map[string]string{"schedule": `{"frequency": "hourly", "interval": 1, "windowStart": "20:00", "windowEnd": "08:00"}`}, wantReason{"schedule.windowEnd", FieldReasonBeforeStart, 0, 0}},
		{"weekdays missing", map[string]string{"schedule": weekly(``)}, wantReason{"schedule.weekdays", FieldReasonRequired, 0, 0}},
		{"weekdays empty", map[string]string{"schedule": weekly(`, "weekdays": []`)}, wantReason{"schedule.weekdays", FieldReasonRequired, 0, 0}},
		{"weekdays type", map[string]string{"schedule": weekly(`, "weekdays": "mon"`)}, wantReason{"schedule.weekdays", FieldReasonWrongType, 0, 0}},
		{"weekday type", map[string]string{"schedule": weekly(`, "weekdays": [1]`)}, wantReason{"schedule.weekdays", FieldReasonWrongType, 0, 0}},
		{"weekday unknown", map[string]string{"schedule": weekly(`, "weekdays": ["mo"]`)}, wantReason{"schedule.weekdays", FieldReasonUnknownValue, 0, 0}},
		{"weekday twice", map[string]string{"schedule": weekly(`, "weekdays": ["mon", "mon"]`)}, wantReason{"schedule.weekdays", FieldReasonDuplicate, 0, 0}},
		{"times missing", map[string]string{"schedule": daily(`, "interval": 1`)}, wantReason{"schedule.times", FieldReasonRequired, 0, 0}},
		{"times empty", map[string]string{"schedule": daily(`, "interval": 1, "times": []`)}, wantReason{"schedule.times", FieldReasonRequired, 0, 0}},
		{"times type", map[string]string{"schedule": daily(`, "interval": 1, "times": "08:00"`)}, wantReason{"schedule.times", FieldReasonWrongType, 0, 0}},
		{"time type", map[string]string{"schedule": daily(`, "interval": 1, "times": [8]`)}, wantReason{"schedule.times", FieldReasonWrongType, 0, 0}},
		{"too many times", map[string]string{"schedule": daily(`, "interval": 1, "times": [` + strings.Join(times25, ",") + `]`)}, wantReason{"schedule.times", FieldReasonTooMany, 0, 24}},
		{"time format", map[string]string{"schedule": daily(`, "interval": 1, "times": ["8 Uhr"]`)}, wantReason{"schedule.times", FieldReasonInvalidFormat, 0, 0}},
		{"time twice", map[string]string{"schedule": daily(`, "interval": 1, "times": ["08:00", "08:00"]`)}, wantReason{"schedule.times", FieldReasonDuplicate, 0, 0}},
		{"startDate missing", map[string]string{"startDate": "-"}, wantReason{"startDate", FieldReasonRequired, 0, 0}},
		{"startDate type", map[string]string{"startDate": `20261123`}, wantReason{"startDate", FieldReasonWrongType, 0, 0}},
		{"startDate format", map[string]string{"startDate": `"2026-02-30"`}, wantReason{"startDate", FieldReasonInvalidFormat, 0, 0}},
		{"startDate range", map[string]string{"startDate": `"1999-12-31"`}, wantReason{"startDate", FieldReasonOutOfRange, 2000, 2099}},
		{"endDate format", map[string]string{"endDate": `"23.11.2026"`}, wantReason{"endDate", FieldReasonInvalidFormat, 0, 0}},
		{"endDate before start", map[string]string{"endDate": `"2026-11-22"`}, wantReason{"endDate", FieldReasonBeforeStart, 0, 0}},
		{"alarm text", map[string]string{"alarm": `"true"`}, wantReason{"alarm", FieldReasonWrongType, 0, 0}},
		{"alarm number", map[string]string{"alarm": `1`}, wantReason{"alarm", FieldReasonWrongType, 0, 0}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			_, err := ParseNewRoutine(reasonBody(t, tt.set))
			checkReason(t, err, tt.want)
		})
	}
}

func TestRoutineReasons_PatchAndBody(t *testing.T) {
	r, err := ParseNewRoutine(reasonBody(t, map[string]string{"endDate": `"2026-12-31"`}))
	if err != nil {
		t.Fatal(err)
	}
	_, _, err = ApplyRoutinePatch(r, map[string]any{"status": "paused"})
	checkReason(t, err, wantReason{"status", FieldReasonNotAllowed, 0, 0})
	_, _, err = ApplyRoutinePatch(r, map[string]any{"startDate": "2027-01-01"})
	checkReason(t, err, wantReason{"startDate", FieldReasonBeforeStart, 0, 0})
	_, _, err = ApplyRoutinePatch(r, map[string]any{"alarm": nil})
	checkReason(t, err, wantReason{"alarm", FieldReasonRequired, 0, 0})
	_, _, err = ApplyRoutinePatch(r, map[string]any{"alarm": "true"})
	checkReason(t, err, wantReason{"alarm", FieldReasonWrongType, 0, 0})
	_, _, err = ApplyRoutinePatch(r, map[string]any{"alarm": 1.0})
	checkReason(t, err, wantReason{"alarm", FieldReasonWrongType, 0, 0})

	// Errors about the whole body have no field and no reason.
	for _, err := range []error{
		func() error { _, err := ParseNewRoutine(nil); return err }(),
		func() error { _, _, err := ApplyRoutinePatch(r, map[string]any{}); return err }(),
	} {
		var re *RoutineError
		if !errors.As(err, &re) || re.Field != "" || re.Reason != "" {
			t.Errorf("body error: %+v", re)
		}
	}
}

func TestRoutineReasons_Pause(t *testing.T) {
	_, err := ParsePauseRequest(map[string]any{"from": "2026-11-23"})
	checkReason(t, err, wantReason{"from", FieldReasonUnknownField, 0, 0})
	_, err = ParsePauseRequest(map[string]any{"until": 5.0})
	checkReason(t, err, wantReason{"until", FieldReasonWrongType, 0, 0})
	_, err = ParsePauseRequest(map[string]any{"until": "2026-13-01"})
	checkReason(t, err, wantReason{"until", FieldReasonInvalidFormat, 0, 0})
	_, err = ParsePauseRequest(map[string]any{"until": "2100-01-01"})
	checkReason(t, err, wantReason{"until", FieldReasonOutOfRange, 2000, 2099})
	before := DateFromYMD(2026, time.November, 22)
	_, _, err = ApplyPause(nil, DateFromYMD(2026, time.November, 23), &before)
	checkReason(t, err, wantReason{"until", FieldReasonBeforeStart, 0, 0})
}

func TestCheckNewLog_TakenAtMinimum(t *testing.T) {
	for _, tc := range []struct{ zone, before, midnight string }{
		{"UTC", "1999-12-31T23:59:59.999Z", "2000-01-01T00:00:00Z"},
		{"Europe/Vienna", "1999-12-31T22:59:59.999Z", "1999-12-31T23:00:00Z"},
		{"America/New_York", "2000-01-01T04:59:59.999Z", "2000-01-01T05:00:00Z"},
	} {
		t.Run(tc.zone, func(t *testing.T) {
			loc, err := CheckTimeZone(tc.zone)
			if err != nil {
				t.Fatal(err)
			}
			now := time.Date(2026, 11, 23, 12, 0, 0, 0, time.UTC)
			body := map[string]any{"status": "done", "source": "manual", "takenAt": tc.midnight}
			l, err := CheckNewLog(Routine{}, body, tc.zone, loc, now)
			if err != nil || l.TakenAt.Format(time.RFC3339) != tc.midnight {
				t.Fatalf("local midnight: got %v, %v", l.TakenAt, err)
			}
			body["takenAt"] = tc.before
			_, err = CheckNewLog(Routine{}, body, tc.zone, loc, now)
			checkReason(t, err, wantReason{"takenAt", FieldReasonOutOfRange, 2000, 0})
		})
	}
}

func TestRoutineReasons_Log(t *testing.T) {
	r, err := ParseNewRoutine(reasonBody(t, map[string]string{"amount": `1`}))
	if err != nil {
		t.Fatal(err)
	}
	now := time.Date(2026, 11, 23, 12, 0, 0, 0, time.UTC)
	log := func(body map[string]any) error {
		_, err := CheckNewLog(r, body, "UTC", time.UTC, now)
		return err
	}
	ok := func(extra map[string]any) map[string]any {
		b := map[string]any{"status": "done", "source": "manual"}
		for k, v := range extra {
			if v == nil {
				delete(b, k)
				continue
			}
			b[k] = v
		}
		return b
	}
	tests := []struct {
		name string
		body map[string]any
		want wantReason
	}{
		{"unknown field", ok(map[string]any{"entryId": "x"}), wantReason{"entryId", FieldReasonUnknownField, 0, 0}},
		{"status missing", ok(map[string]any{"status": nil}), wantReason{"status", FieldReasonRequired, 0, 0}},
		{"status type", ok(map[string]any{"status": 1.0}), wantReason{"status", FieldReasonWrongType, 0, 0}},
		{"status unknown", ok(map[string]any{"status": "maybe"}), wantReason{"status", FieldReasonUnknownValue, 0, 0}},
		{"source missing", ok(map[string]any{"source": nil}), wantReason{"source", FieldReasonRequired, 0, 0}},
		{"source entry", ok(map[string]any{"source": "entry"}), wantReason{"source", FieldReasonUnknownValue, 0, 0}},
		{"dueAt type", ok(map[string]any{"dueAt": 5.0}), wantReason{"dueAt", FieldReasonWrongType, 0, 0}},
		{"dueAt format", ok(map[string]any{"dueAt": "morgen"}), wantReason{"dueAt", FieldReasonInvalidFormat, 0, 0}},
		{"dueAt no occurrence", ok(map[string]any{"dueAt": "2026-11-23T09:30:00Z"}), wantReason{"dueAt", FieldReasonUnknownValue, 0, 0}},
		{"dueAt future", ok(map[string]any{"dueAt": "2026-11-24T08:00:00Z"}), wantReason{"dueAt", FieldReasonInFuture, 0, 0}},
		{"dueAt before takenAt range", ok(map[string]any{"dueAt": "2026-11-24T08:00:00Z", "takenAt": "1999-12-31T00:00:00Z"}), wantReason{"dueAt", FieldReasonInFuture, 0, 0}},
		{"takenAt before skipped amount", ok(map[string]any{"takenAt": "1999-12-31T00:00:00Z", "status": "skipped", "amount": 1.0}), wantReason{"takenAt", FieldReasonOutOfRange, 2000, 0}},
		{"takenAt future", ok(map[string]any{"takenAt": "2026-11-23T13:00:00Z"}), wantReason{"takenAt", FieldReasonInFuture, 0, 0}},
		{"amount type", ok(map[string]any{"amount": "2"}), wantReason{"amount", FieldReasonWrongType, 0, 0}},
		{"amount range", ok(map[string]any{"amount": -1.0}), wantReason{"amount", FieldReasonOutOfRange, 0, 100000}},
		{"amount skipped", ok(map[string]any{"status": "skipped", "amount": 1.0}), wantReason{"amount", FieldReasonNotAllowed, 0, 0}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			checkReason(t, log(tt.body), tt.want)
		})
	}
}
