// The run's log records, as the pipeline emits them: every message the
// sysml-publish CLI reports goes to stderr as one structured NDJSON
// record (the tool's -log-format json, CLI-6) — level, time, msg, and
// the record's keyword fields (element, diagnostic, page, macro,
// location, path, ...). Lines that are not records — the usage errors
// the CLI writes as raw lines before the logger exists — are kept raw
// for the failure message.

export interface LogRecord {
  level: string;
  time?: string;
  msg: string;
  [keyword: string]: unknown;
}

// parseRecord answers the record one line of the run's output carries,
// or undefined when the line is not one.
export function parseRecord(line: string): LogRecord | undefined {
  const s = line.trim();
  if (!s.startsWith("{")) {
    return undefined;
  }
  try {
    const o: unknown = JSON.parse(s);
    if (isRecord(o)) {
      return o;
    }
  } catch {
    // not a record
  }
  return undefined;
}

function isRecord(o: unknown): o is LogRecord {
  if (typeof o !== "object" || o === null) {
    return false;
  }
  const r = o as Record<string, unknown>;
  return typeof r.level === "string" && typeof r.msg === "string";
}

// rawLines are the lines of the run's output that carry no record —
// the raw usage errors (exit 2) and anything else a run writes as
// plain text.
export function rawLines(lines: readonly string[]): string[] {
  return lines.filter((l) => l.trim() !== "" && parseRecord(l) === undefined);
}
