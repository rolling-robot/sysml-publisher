// The log record parser (src/log.ts) in plain node: every message the
// sysml-publish CLI reports is one NDJSON record (CLI-6, whose JSON
// records the extension parses — the string keyword values are the
// values themselves, the raw_value fix); the lines that are not
// records are the raw usage errors.
import * as assert from "node:assert";
import { parseRecord, rawLines } from "../../src/log";

describe("parseRecord", () => {
  it("reads a record's level, msg and keywords", () => {
    const r = parseRecord('{"level":"info","time":"2026-12-11T07:02:52Z","msg":"site published","pages":4}');
    assert.ok(r);
    assert.equal(r.level, "info");
    assert.equal(r.msg, "site published");
    assert.equal(r.pages, 4);
  });

  it("keeps a record's own field named like a keyword apart", () => {
    const r = parseRecord('{"level":"warn","msg":"m","page":"M::p","macro":"sysml-doc","location":"f:1"}');
    assert.ok(r);
    assert.equal(r.page, "M::p");
    assert.equal(r.macro, "sysml-doc");
    assert.equal(r.location, "f:1");
  });

  it("answers undefined for the raw lines a run also writes", () => {
    assert.equal(parseRecord("sysml-publish: a usage error"), undefined);
    assert.equal(parseRecord(""), undefined);
    assert.equal(parseRecord("   "), undefined);
  });

  it("answers undefined for JSON that is not a record", () => {
    assert.equal(parseRecord("[1,2]"), undefined);
    assert.equal(parseRecord('"just a string"'), undefined);
    assert.equal(parseRecord('{"level":"info"}'), undefined); // no msg
    assert.equal(parseRecord('{"msg":"m"}'), undefined);      // no level
  });

  it("answers undefined for broken JSON", () => {
    assert.equal(parseRecord("{level:info}"), undefined);
  });
});

describe("rawLines", () => {
  it("answers the lines that carry no record, blanks gone", () => {
    assert.deepEqual(
      rawLines([
        '{"level":"info","msg":"site published"}',
        "sysml-publish: no SysML service address (CLI-9)",
        "",
        "   ",
      ]),
      ["sysml-publish: no SysML service address (CLI-9)"],
    );
  });

  it("answers nothing when every line is a record", () => {
    assert.deepEqual(rawLines(['{"level":"info","msg":"m"}']), []);
  });
});
