use std::collections::HashMap;

use serde_json::{json, Value};

#[path = "queue_ops/dart_sort.rs"]
pub(crate) mod dart_sort;

pub fn update_top_order(request: &Value) -> Value {
    let current = strings(request, "currentOrder");
    let queue_id = text(request, "queueId");
    let mut next = current
        .into_iter()
        .filter(|id| id != queue_id)
        .collect::<Vec<_>>();
    if request
        .get("isOverride")
        .and_then(Value::as_bool)
        .unwrap_or(false)
    {
        next.insert(0, queue_id.to_string());
    } else {
        next.push(queue_id.to_string());
    }
    json!({"order": next})
}

pub fn prune_top_order(request: &Value) -> Value {
    let order = strings(request, "sessionTopOrder");
    if order.is_empty() {
        return json!({"order": []});
    }
    let queue = request
        .get("queue")
        .and_then(Value::as_array)
        .cloned()
        .unwrap_or_default();
    let current_index = request
        .get("currentIndex")
        .and_then(Value::as_i64)
        .unwrap_or(-1);
    let next = order
        .into_iter()
        .filter(|id| {
            queue
                .iter()
                .position(|item| item.get("queueId").and_then(Value::as_str) == Some(id))
                .is_some_and(|index| index as i64 > current_index)
        })
        .collect::<Vec<_>>();
    json!({"order": next})
}

pub fn plan_reorder(request: &Value) -> Value {
    let length = request.get("length").and_then(Value::as_u64).unwrap_or(0) as usize;
    let old_index = request
        .get("oldIndex")
        .and_then(Value::as_i64)
        .unwrap_or(-1);
    let new_index = request
        .get("newIndex")
        .and_then(Value::as_i64)
        .unwrap_or(-1);

    if length == 0 || old_index < 0 || old_index as usize >= length {
        return json!({"valid": false});
    }

    let mut target = new_index.clamp(0, length as i64) as usize;
    if (old_index as usize) < target {
        target -= 1;
    }
    if target >= length || old_index as usize == target {
        return json!({"valid": false});
    }
    json!({"valid": true, "from": old_index, "to": target})
}

pub fn plan_jump(request: &Value) -> Value {
    let queue_ids = strings(request, "queueIds");
    let current = request
        .get("currentIndex")
        .and_then(Value::as_i64)
        .unwrap_or(-1);
    if current < 0 || current as usize >= queue_ids.len() {
        return json!({"valid": false});
    }
    let queue_id = text(request, "queueId");
    let Some(source) = queue_ids.iter().position(|id| id == queue_id) else {
        return json!({"valid": false});
    };
    if source as i64 == current {
        return json!({"valid": false});
    }
    let target = current + 1;
    if source as i64 > current {
        if source as i64 == target {
            return json!({"valid": false});
        }
        json!({"valid": true, "from": source, "to": target, "source": source})
    } else {
        json!({"valid": true, "from": Value::Null, "to": target, "source": source})
    }
}

pub fn plan_move_upcoming_to_top(request: &Value) -> Value {
    let queue_ids = strings(request, "queueIds");
    let current = request
        .get("currentIndex")
        .and_then(Value::as_i64)
        .unwrap_or(-1);
    if current < 0 || current as usize >= queue_ids.len() {
        return json!({"valid": false});
    }
    let queue_id = text(request, "queueId");
    let Some(source) = queue_ids.iter().position(|id| id == queue_id) else {
        return json!({"valid": false});
    };
    if source as i64 <= current {
        return json!({"valid": false});
    }

    let order = strings(request, "sessionTopOrder");
    let start = current as usize + 1;
    let target = if order.iter().any(|id| id == queue_id) {
        start
    } else {
        priority_end(&queue_ids, start, &order)
    };
    json!({"valid": true, "from": source, "to": target})
}

fn priority_end(queue_ids: &[String], start: usize, order: &[String]) -> usize {
    start
        + queue_ids[start..]
            .iter()
            .take_while(|id| order.contains(id))
            .count()
}

pub fn plan_play_next(request: &Value) -> Value {
    let mut queue_ids = strings(request, "queueIds");
    let mut filenames = strings(request, "filenames");
    if queue_ids.len() != filenames.len() {
        return json!({"valid": false});
    }
    let current = request
        .get("currentIndex")
        .and_then(Value::as_i64)
        .unwrap_or(-1);
    let candidate_filename = text(request, "candidateFilename");
    let start = current.saturating_add(1).clamp(0, filenames.len() as i64) as usize;
    let siblings = strings(request, "mergedSiblings");
    let removed = (start..filenames.len())
        .rev()
        .filter(|&index| {
            filenames[index] != candidate_filename && siblings.contains(&filenames[index])
        })
        .collect::<Vec<_>>();
    for &index in &removed {
        filenames.remove(index);
        queue_ids.remove(index);
    }
    let upcoming = filenames
        .iter()
        .enumerate()
        .skip(start)
        .find_map(|(index, filename)| (filename == candidate_filename).then_some(index));
    let session_top_order = strings(request, "sessionTopOrder");

    let target = priority_end(&queue_ids, start, &session_top_order);
    if let Some(source) = upcoming {
        let to = source.min(target);
        json!({"valid": true, "from": source, "to": to, "source": source, "remove": removed})
    } else {
        json!({"valid": true, "from": Value::Null, "to": target, "source": Value::Null,
            "remove": removed})
    }
}

pub fn restore_cursor(request: &Value) -> Value {
    let ids = strings(request, "queueIds");
    let filenames = strings(request, "filenames");
    let surviving = strings(request, "survivingIds");
    let saved_id = text(request, "currentId");
    let saved_filename = text(request, "currentFilename");
    let previous = ids.iter().position(|id| id == saved_id).or_else(|| {
        filenames
            .iter()
            .take(ids.len())
            .position(|filename| filename == saved_filename)
    });
    let Some(previous) = previous else {
        return json!({"index": 0, "resume": false});
    };
    let positions: HashMap<_, _> = surviving
        .iter()
        .enumerate()
        .map(|(index, id)| (id, index))
        .collect();
    if let Some(index) = positions.get(&ids[previous]) {
        return json!({"index": index, "resume": true});
    }
    let index = ids[previous + 1..]
        .iter()
        .find_map(|id| positions.get(id).copied())
        .unwrap_or_else(|| surviving.len().saturating_sub(1));
    json!({"index": index, "resume": false})
}

pub fn apply_plan(request: &Value) -> Value {
    let length = request.get("length").and_then(Value::as_u64).unwrap_or(0) as usize;
    let from_value = request.get("from");
    let from = if from_value.is_none_or(Value::is_null) {
        None
    } else if let Some(index) = from_value.and_then(Value::as_i64) {
        if index < 0 {
            return json!({"valid": false});
        }
        Some(index as usize)
    } else {
        return json!({"valid": false});
    };
    let to = request.get("to").and_then(Value::as_u64).unwrap_or(0) as usize;
    if from.is_some_and(|index| index >= length) {
        return json!({"valid": false});
    }
    let mut order = (0..length).collect::<Vec<_>>();
    if let Some(index) = from {
        order.remove(index);
    }
    order.insert(to.min(order.len()), length);
    json!({"valid": true, "order": order})
}

fn strings(value: &Value, key: &str) -> Vec<String> {
    value
        .get(key)
        .and_then(Value::as_array)
        .into_iter()
        .flatten()
        .filter_map(Value::as_str)
        .map(str::to_string)
        .collect()
}

fn text<'a>(value: &'a Value, key: &str) -> &'a str {
    value.get(key).and_then(Value::as_str).unwrap_or("")
}
