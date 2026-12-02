const timestampPattern = /^(\d{4}-\d{2}-\d{2})T(\d{2}:\d{2}:\d{2})(?:\.(\d{1,6}))?(Z|[+-]\d{2}:\d{2})$/i;

function normalizeTimestamp(value) {
  if (typeof value !== "string" || value !== value.trim()) {
    return null;
  }
  const match = timestampPattern.exec(value);
  if (!match) {
    return null;
  }

  const [, date, time, fraction = "", zone] = match;
  const local = `${date}T${time}`;
  const milliseconds = Date.parse(`${local}Z`);
  if (!Number.isFinite(milliseconds) || new Date(milliseconds).toISOString().slice(0, 19) !== local ||
      date.startsWith("0000-")) {
    return null;
  }

  let offset = 0;
  if (zone.toUpperCase() !== "Z") {
    const hours = Number(zone.slice(1, 3));
    const minutes = Number(zone.slice(4, 6));
    if (hours > 23 || minutes > 59) {
      return null;
    }
    offset = (zone[0] === "-" ? -1 : 1) * (hours * 60 + minutes);
  }

  const utc = new Date(milliseconds - offset * 60_000);
  if (utc.getUTCFullYear() < 1 || utc.getUTCFullYear() > 9999) {
    return null;
  }

  return `${utc.toISOString().slice(0, 19)}.${fraction.padEnd(6, "0")}Z`;
}

export function dateRange({ from: rawFrom, to: rawTo }) {
  const from = rawFrom === undefined ? undefined : normalizeTimestamp(rawFrom);
  const to = rawTo === undefined ? undefined : normalizeTimestamp(rawTo);
  return from === null || to === null || (from && to && from >= to) ? null : { from, to };
}
