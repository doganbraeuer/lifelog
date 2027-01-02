package reading

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"testing"

	"lifelog/backend/internal/core"
)

// readPromptSHA256 is the SHA-256 of the read instruction and schema for
// photos and PDFs. The read prompt determines the full text of uploaded files
// and with it their chunks, vectors and the calibration of the threshold
// (docs/API.md, section 4, "Recalibrate the threshold"). A change must be
// deliberate: run cmd/calibrate again, then update this value.
//
// 2026-12-03 (flag and reference per fact, plan of 30.11., point H): the
// instruction for fullText is unchanged. Checked with cmd/readcheck
// (52/52 values, all lab marks right). cmd/calibrate still to run on the
// server (Atlas only accepts its IP).
//
// 2026-12-26 (context per fact): the instruction for fullText is unchanged
// again, so cmd/calibrate was not run. What the change does to the values is
// measured with cmd/readcheck (docs/ocr/README.md).
//
// 2027-01-01 (kinds, fields, row and own date from the definitions; no words of
// one area any more): the instruction for fullText is unchanged once more
// (TestFullTextInstruction_Unchanged), so cmd/calibrate is not run. What the
// models read of every kind with it: the exam in docs/ocr. Switching a kind on
// changes the value too.
const readPromptSHA256 = "4e1a41dccd3b3558d3e0cfb27212a15fac842553ff39aec19c16fb238237dc92"

func TestReadPrompt_Unchanged(t *testing.T) {
	rules := core.RulesFor("health")
	schema, err := json.Marshal(Schema(rules))
	if err != nil {
		t.Fatal(err)
	}
	sum := sha256.Sum256(append([]byte(Instruction(rules)+"\n"), schema...))
	if got := hex.EncodeToString(sum[:]); got != readPromptSHA256 {
		t.Errorf("the read prompt for files changed (SHA-256 %s).\n"+
			"Run cmd/calibrate again before changing it, then update readPromptSHA256.", got)
	}
	// The same hash is stored with every entry.
	if got := Version(rules); got != readPromptSHA256[:12] {
		t.Errorf("Version %q, want the beginning of %s", got, readPromptSHA256)
	}
}
