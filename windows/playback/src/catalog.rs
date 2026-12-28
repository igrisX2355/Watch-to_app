use crate::{client, read, Result};
use serde_json::{json, Value};
use std::collections::HashSet;

pub fn valid_id(id: &str) -> bool {
    id.len() == 11
        && id
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'_'))
}

pub async fn call(endpoint: &str, mut body: Value) -> Result<Value> {
    body["context"] =
        json!({"client":{"clientName":"WEB","clientVersion":"2.20251120.01.00","hl":"en"}});
    let response = client()?
        .post(format!(
            "https://www.youtube.com/youtubei/v1/{endpoint}?prettyPrint=false"
        ))
        .json(&body)
        .send()
        .await
        .map_err(crate::network)?;
    let data = read(response, 8 << 20).await?;
    serde_json::from_slice(&data).map_err(|_| "INVALID_RESPONSE")
}

fn text(value: &Value) -> String {
    for field in ["simpleText", "content"] {
        if let Some(label) = value[field].as_str() {
            return label.trim().to_owned();
        }
    }
    value["runs"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(|run| run["text"].as_str())
        .collect()
}

fn duration(label: &str) -> Option<u64> {
    if !label.contains(':') {
        return None;
    }
    label.split(':').try_fold(0u64, |seconds, part| {
        seconds.checked_mul(60)?.checked_add(part.parse().ok()?)
    })
}

fn find<'a>(value: &'a Value, key: &str) -> Option<&'a Value> {
    match value {
        Value::Object(map) => map
            .get(key)
            .or_else(|| map.values().find_map(|child| find(child, key))),
        Value::Array(items) => items.iter().find_map(|child| find(child, key)),
        _ => None,
    }
}

#[derive(Default)]
struct Page {
    seen: HashSet<String>,
    items: Vec<Value>,
    next: Option<String>,
}

impl Page {
    fn video(&mut self, item: &Value) {
        let Some(id) = item["videoId"]
            .as_str()
            .or_else(|| item["contentId"].as_str())
        else {
            return;
        };
        if !valid_id(id) || item.get("upcomingEventData").is_some() || self.seen.contains(id) {
            return;
        }
        let title = text(
            item.get("title")
                .or_else(|| find(&item["metadata"], "title"))
                .unwrap_or(&Value::Null),
        );
        if title.is_empty() {
            return;
        }
        let channel = ["ownerText", "longBylineText", "shortBylineText"]
            .iter()
            .map(|key| text(&item[*key]))
            .find(|label| !label.is_empty())
            .or_else(|| {
                find(&item["metadata"], "metadataParts").map(|parts| text(&parts[0]["text"]))
            })
            .unwrap_or_else(|| "YouTube".into());
        let label = item
            .get("lengthText")
            .map(text)
            .or_else(|| {
                find(item, "thumbnailOverlayTimeStatusRenderer")
                    .map(|overlay| text(&overlay["text"]))
            })
            .or_else(|| {
                find(item, "thumbnailBadgeViewModel")
                    .and_then(|badge| badge["text"].as_str())
                    .map(str::to_owned)
            })
            .unwrap_or_default();
        let live = label.eq_ignore_ascii_case("live")
            || find(item, "style")
                .and_then(Value::as_str)
                .is_some_and(|style| style.contains("LIVE"));
        self.seen.insert(id.to_owned());
        self.items.push(json!({"id":id,"title":title,"channel":channel,"durationSec":duration(&label).unwrap_or_default(),
            "thumbnail":format!("https://i.ytimg.com/vi/{id}/hqdefault.jpg"),"isLive":live,"fromYoutube":true}));
    }

    fn walk(&mut self, value: &Value) {
        match value {
            Value::Object(map) => {
                for (key, child) in map {
                    match key.as_str() {
                        "videoRenderer"
                        | "compactVideoRenderer"
                        | "gridVideoRenderer"
                        | "videoWithContextRenderer"
                        | "lockupViewModel" => self.video(child),
                        "continuationItemRenderer" | "continuationItemViewModel" => {
                            if let Some(token) = find(child, "token")
                                .and_then(Value::as_str)
                                .filter(|token| !token.is_empty())
                            {
                                self.next = Some(token.to_owned());
                            }
                        }
                        "adSlotRenderer"
                        | "promotedVideoRenderer"
                        | "menu"
                        | "header"
                        | "frameworkUpdates"
                        | "playerOverlays"
                        | "topbar" => (),
                        _ => self.walk(child),
                    }
                }
            }
            Value::Array(items) => {
                for item in items {
                    self.walk(item);
                }
            }
            _ => (),
        }
    }
}

pub async fn search(args: &Value) -> Result<Value> {
    let query = args["query"].as_str().unwrap_or_default().trim();
    let endpoint = if query.is_empty() { "browse" } else { "search" };
    let body = match args["cursor"].as_str() {
        Some(cursor) => json!({"continuation":cursor}),
        None if query.is_empty() => json!({"browseId":"FEwhat_to_watch"}),
        None => json!({"query":query}),
    };
    let response = call(endpoint, body).await?;
    let mut page = Page::default();
    page.walk(&response);
    if query.is_empty() && page.items.is_empty() && page.next.is_none() && args["cursor"].is_null()
    {
        return Err("EMPTY_PAGE");
    }
    Ok(json!({"items":page.items,"next":page.next}))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn continuation_keeps_unique_videos_and_ignores_ads() {
        let mut page = Page::default();
        let item = json!({"videoRenderer":{"videoId":"abcdefghijk","title":{"runs":[{"text":"Concert"}]},"lengthText":{"simpleText":"1:02:03"}}});
        page.walk(&json!({"onResponseReceivedCommands":[{"appendContinuationItemsAction":{"continuationItems":[item,item,
            {"adSlotRenderer":{"videoRenderer":{"videoId":"zzzzzzzzzzz","title":{"simpleText":"promo"}}}},
            {"continuationItemRenderer":{"continuationEndpoint":{"continuationCommand":{"token":"next"}}}}]}}]}));
        assert_eq!(page.items.len(), 1);
        assert_eq!(page.items[0]["durationSec"], 3723);
        assert_eq!(page.next.as_deref(), Some("next"));
    }
}
