///|
fn date_utc(raw : String?) -> String? {
  guard raw is Some(text) else { return None }
  let parsed = @moondate.parse(text) catch { _ => return rss_date(text) }
  parsed.astimezone(Utc).map(time => time.isoformat())
}

///|
/// 兼容两位或四位年份、可选星期和秒数。先解析 RFC 822 的旧式时区名。
fn rss_date(text : String) -> String? {
  let date = match text.split_once(",") {
    Some((_, rest)) => rest.trim()
    None => text[:]
  }
  guard date.rev_split_once(" ") is Some((date, offset)) else { return None }
  let offset = match offset.to_upper() {
    "UT" | "UTC" | "GMT" | "Z" => "+0000"
    "EDT" => "-0400"
    "EST" | "CDT" => "-0500"
    "CST" | "MDT" => "-0600"
    "MST" | "PDT" => "-0700"
    "PST" => "-0800"
    other => other.to_owned()
  }
  guard date.split(" ").filter(x => !x.is_empty()).collect()
    is [_, _, year, clock] else {
    return None
  }
  let year = if year.length() == 2 { "%y" } else { "%Y" }
  let clock = if clock.length() <= 5 { "%H:%M" } else { "%H:%M:%S" }
  let parsed = @moondate.strptime(
    "\{date} \{offset}",
    "%d %b \{year} \{clock} %z",
  ) catch {
    _ => return None
  }
  parsed.astimezone(Utc).map(time => time.isoformat())
}
