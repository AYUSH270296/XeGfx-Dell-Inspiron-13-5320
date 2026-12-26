//! A very large module that failed as written, cut down to what its function constants select before it is tried again.
//!
//! MPSNDArray's matrix-vector kernels hold one instance of their body per pair of operand types (186 calls in
//! `NDArrayVectorMatrixMultiply_1_4`, 15 MB of text) and choose one with branches on globals that the static initializer
//! computes from the function constants. The emitter folds those branches itself, but only after the whole text has been
//! read, and the retry for pointers that cross a call inlines every instance first: the 1,056 calls of that kernel make a
//! body of 353,000 lines that is copied once per call, which takes minutes. With the branches folded here, one instance is
//! left. Only a module that already failed gets here, and only a large one: every other translation stays as it was.

use super::globals::{eval_static_rhs, static_init_foldable_values, StaticValue};
use crate::fxhash::{HashMap, HashSet};
use std::ops::Range;

// chosen: a retry of less text than this ends within a second or two as it is
pub(crate) const LARGE_MODULE_BYTES: usize = 4 << 20;

pub(crate) fn prune_large_module(ll: &str) -> Option<String> {
    if ll.len() < LARGE_MODULE_BYTES {
        return None;
    }
    let pruned = prune_constant_branches(ll)?;
    Some(crate::native::drop_unreferenced_internal_functions(&pruned).unwrap_or(pruned))
}

fn prune_constant_branches(ll: &str) -> Option<String> {
    let values = static_init_foldable_values(ll);
    if values.is_empty() {
        return None;
    }
    let lines: Vec<&str> = ll.lines().collect();
    let mut out = String::with_capacity(ll.len());
    let mut changed = false;
    let mut i = 0;
    while i < lines.len() {
        let line = lines[i];
        push(&mut out, line);
        i += 1;
        if !(line.starts_with("define") && line.trim_end().ends_with('{')) {
            continue;
        }
        let start = i;
        while i < lines.len() && lines[i].trim() != "}" {
            i += 1;
        }
        let mut body: Vec<String> = lines[start..i].iter().map(|l| l.to_string()).collect();
        if !crate::air_static_init::define_line_declares_static_initializer(line.trim()) {
            // a merge left with one value can decide a further branch
            for _ in 0..4 {
                let Some(next) = prune_body(&body, &values) else { break };
                body = next;
                changed = true;
            }
        }
        for l in &body {
            push(&mut out, l);
        }
    }
    changed.then_some(out)
}

fn push(out: &mut String, line: &str) {
    out.push_str(line);
    out.push('\n');
}

fn code(line: &str) -> &str {
    line.split(';').next().unwrap_or(line).trim()
}

struct Block {
    label: Option<String>,
    lines: Range<usize>, // without the label line
    terminator: Range<usize>,
    targets: Vec<String>, // one per edge
    decided: Option<String>,
}

fn block_label(line: &str) -> Option<&str> {
    if line.starts_with(char::is_whitespace) {
        return None;
    }
    code(line).strip_suffix(':').filter(|l| !l.is_empty())
}

fn label_operands(text: &str) -> Option<Vec<String>> {
    let mut out = Vec::new();
    let mut rest = text;
    while let Some(at) = rest.find("label %") {
        rest = &rest[at + "label %".len()..];
        let end = if rest.starts_with('"') { rest[1..].find('"')? + 2 } else {
            rest.find(|c: char| !(c.is_ascii_alphanumeric() || "._$-".contains(c))).unwrap_or(rest.len())
        };
        out.push(rest[..end].to_string());
        rest = &rest[end..];
    }
    Some(out)
}

// None when the body holds anything this does not read: it is then left as written.
fn split_blocks(body: &[String]) -> Option<Vec<Block>> {
    let mut blocks = Vec::new();
    let mut i = 0;
    while i < body.len() {
        if code(&body[i]).is_empty() {
            i += 1;
            continue;
        }
        let label = block_label(&body[i]).map(str::to_string);
        if label.is_none() && !blocks.is_empty() {
            return None;
        }
        if label.is_some() {
            i += 1;
        }
        let start = i;
        loop {
            let line = code(body.get(i)?);
            if line.ends_with(':') && block_label(&body[i]).is_some() {
                return None;
            }
            let first = line.split_whitespace().next().unwrap_or("");
            if !matches!(first, "br" | "switch" | "ret" | "unreachable") {
                if matches!(first, "indirectbr" | "invoke" | "callbr" | "resume") {
                    return None;
                }
                i += 1;
                continue;
            }
            let at = i;
            let mut text = line.to_string();
            if first == "switch" {
                while !text.ends_with(']') && !text.contains("], !") {
                    i += 1;
                    text.push(' ');
                    text.push_str(code(body.get(i)?));
                }
            }
            i += 1;
            let targets = label_operands(&text)?;
            blocks.push(Block { label, lines: start..at, terminator: at..i, targets, decided: Some(text) });
            break;
        }
    }
    Some(blocks)
}

fn local_int(token: &str, env: &HashMap<String, StaticValue>) -> Option<u64> {
    match env.get(token)? {
        StaticValue::Bool(v) => Some(u64::from(*v)),
        StaticValue::Int(v) => Some(*v),
        StaticValue::Vector(_) => None,
    }
}

// The one target a terminator takes, when the values known decide it.
fn decide(text: &str, targets: &[String], env: &HashMap<String, StaticValue>) -> Option<String> {
    if let Some(rest) = text.strip_prefix("br i1 ") {
        let cond = match rest.split(',').next()?.trim() {
            "true" => true,
            "false" => false,
            token => local_int(token, env)? & 1 == 1,
        };
        return (targets.len() == 2).then(|| targets[usize::from(!cond)].clone());
    }
    let rest = text.strip_prefix("switch i")?;
    let (width, rest) = rest.split_once(' ')?;
    let width: u32 = width.parse().ok().filter(|w| (1..=64).contains(w))?;
    let mask = u64::MAX >> (64 - width);
    let selector = local_int(rest.split(',').next()?.trim(), env)? & mask;
    let cases = &rest[rest.find('[')? + 1..rest.rfind(']')?];
    let mut arms = 0;
    let mut taken = None;
    for (index, case) in cases.split(&format!("i{width} ")).skip(1).enumerate() {
        let value = case.split(',').next()?.trim();
        let value = value.parse::<i64>().map(|v| v as u64).or_else(|_| value.parse::<u64>()).ok()? & mask;
        if value == selector && taken.is_none() {
            taken = Some(targets.get(index + 1)?.clone());
        }
        arms += 1;
    }
    (arms + 1 == targets.len()).then(|| taken.unwrap_or_else(|| targets[0].clone()))
}

fn known_values(body: &[String], values: &HashMap<String, StaticValue>) -> HashMap<String, StaticValue> {
    let mut env: HashMap<String, StaticValue> = HashMap::default();
    for raw in body {
        let line = code(raw);
        let Some((name, rhs)) = line.split_once(" = ") else { continue };
        let (name, rhs) = (name.trim(), rhs.trim());
        if !name.starts_with('%') || rhs.contains("call ") {
            continue;
        }
        // only a load of the whole global: one of its elements is another value
        if rhs.starts_with("load ") && !rhs.split_once(", ptr addrspace(2) ").is_some_and(|(_, address)| address.starts_with('@')) {
            continue;
        }
        if let Some(arms) = rhs.strip_prefix("phi ").and_then(phi_arms) {
            if let [(_, value, _)] = arms.as_slice() {
                if let Some(v) = env.get(value.as_str()).cloned() {
                    env.insert(name.to_string(), v);
                }
            }
            continue;
        }
        if let Some(value) = eval_static_rhs(rhs, &env, values) {
            env.insert(name.to_string(), value);
        }
    }
    env
}

// (byte range in the text, value, predecessor) of every incoming edge of `<type> [ v, %p ], [ v, %p ]`.
fn phi_arms(text: &str) -> Option<Vec<(Range<usize>, String, String)>> {
    let mut arms = Vec::new();
    let (mut depth, mut open, mut comma, mut quoted) = (0usize, 0usize, None, false);
    for (at, c) in text.char_indices() {
        match c {
            '"' => quoted = !quoted,
            _ if quoted => {}
            '[' | '(' | '{' | '<' => {
                if depth == 0 {
                    open = at;
                    comma = None;
                }
                depth += 1;
            }
            ',' if depth == 1 => comma = Some(at),
            ']' | ')' | '}' | '>' => {
                depth = depth.checked_sub(1)?;
                if let (0, ']', '[', Some(comma)) = (depth, c, text[open..].chars().next()?, comma) {
                    let from = text[comma + 1..at].trim().strip_prefix('%')?.to_string();
                    arms.push((open..at + 1, text[open + 1..comma].trim().to_string(), from));
                }
            }
            _ => {}
        }
    }
    (depth == 0 && !arms.is_empty()).then_some(arms)
}

fn prune_body(body: &[String], values: &HashMap<String, StaticValue>) -> Option<Vec<String>> {
    let mut blocks = split_blocks(body)?;
    let env = known_values(body, values);
    let mut any = false;
    for block in &mut blocks {
        let text = block.decided.take()?;
        if block.targets.len() > 1 {
            block.decided = decide(&text, &block.targets, &env);
            if let Some(target) = &block.decided {
                block.targets = vec![target.clone()];
                any = true;
            }
        }
    }
    if !any {
        return None;
    }
    let mut index: HashMap<&str, usize> = HashMap::default();
    for (i, block) in blocks.iter().enumerate() {
        if let Some(label) = &block.label {
            if index.insert(label, i).is_some() {
                return None;
            }
        }
    }
    let mut live = vec![false; blocks.len()];
    let mut edges: HashSet<(usize, usize)> = HashSet::default();
    let mut work = vec![0usize];
    live[0] = true;
    while let Some(from) = work.pop() {
        for target in &blocks[from].targets {
            let to = *index.get(target.as_str())?;
            edges.insert((from, to));
            if !live[to] {
                live[to] = true;
                work.push(to);
            }
        }
    }
    let mut out = Vec::new();
    for (i, block) in blocks.iter().enumerate() {
        if !live[i] {
            continue;
        }
        if block.label.is_some() {
            out.push(body[block.lines.start - 1].clone());
        }
        for raw in &body[block.lines.clone()] {
            let line = code(raw);
            let Some((head, arms_text)) = line.split_once(" = phi ") else {
                out.push(raw.clone());
                continue;
            };
            let arms = phi_arms(arms_text)?;
            let mut once: HashSet<usize> = HashSet::default();
            let mut kept = Vec::new();
            for (range, _, from) in &arms {
                // a predecessor with no label of its own is the entry block
                let from = index.get(from.as_str()).copied().unwrap_or(0);
                let folded = blocks[from].decided.is_some();
                if edges.contains(&(from, i)) && (!folded || once.insert(from)) {
                    kept.push(&arms_text[range.clone()]);
                }
            }
            if kept.is_empty() {
                return None;
            }
            if kept.len() == arms.len() {
                out.push(raw.clone());
            } else {
                let indent = &raw[..raw.len() - raw.trim_start().len()];
                out.push(format!("{indent}{head} = phi {}{}", &arms_text[..arms[0].0.start], kept.join(", ")));
            }
        }
        match &block.decided {
            Some(target) => out.push(format!("  br label %{target}")),
            None => out.extend(body[block.terminator.clone()].iter().cloned()),
        }
        out.push(String::new());
    }
    Some(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    const DISPATCH: &str = r#"@fc.MTL_FC_INIT_1_b = internal addrspace(2) externally_initialized constant i8 1, section "air.fc_initializer", align 1
@isFloat = internal unnamed_addr addrspace(2) global i8 0, align 1
@isHalf = internal unnamed_addr addrspace(2) global i8 0, align 1
@width = internal unnamed_addr addrspace(2) global i16 0, align 2

define internal void @_GLOBAL__sub_I_k.metal() #0 section "air.static_init" {
  %1 = load i8, ptr addrspace(2) @fc.MTL_FC_INIT_1_b, align 1
  %2 = icmp ne i8 %1, 0
  %3 = zext i1 %2 to i8
  store i8 %3, ptr addrspace(2) @isFloat, align 1
  %4 = icmp eq i8 %1, 0
  %5 = zext i1 %4 to i8
  store i8 %5, ptr addrspace(2) @isHalf, align 1
  %6 = zext i8 %1 to i16
  store i16 %6, ptr addrspace(2) @width, align 2
  ret void
}

define void @k(ptr addrspace(1) %0, i32 %1) {
  %3 = load i8, ptr addrspace(2) @isHalf, align 1
  %4 = icmp eq i8 %3, 0
  br i1 %4, label %6, label %5

5:                                                ; preds = %2
  call void @half_instance(ptr addrspace(1) %0)
  br label %6

6:                                                ; preds = %5, %2
  %7 = phi i32 [ 9, %2 ], [ 3, %5 ]
  %8 = load i16, ptr addrspace(2) @width, align 2
  switch i16 %8, label %12 [
    i16 1, label %9
    i16 2, label %11
  ]

9:                                                ; preds = %6
  %10 = icmp eq i32 %1, 0
  br i1 %10, label %11, label %12

11:                                               ; preds = %9, %6
  call void @float_instance(ptr addrspace(1) %0, i32 %7)
  br label %12

12:                                               ; preds = %11, %9, %6
  %13 = phi i32 [ 0, %6 ], [ 1, %9 ], [ 2, %11 ]
  ret void
}

define internal void @half_instance(ptr addrspace(1) %0) {
  ret void
}

define internal void @float_instance(ptr addrspace(1) %0, i32 %1) {
  ret void
}
"#;

    #[test]
    fn a_small_module_is_left_as_written() {
        assert_eq!(prune_large_module(DISPATCH), None);
    }

    #[test]
    fn branches_the_constants_decide_go_with_their_blocks_and_edges() {
        let text = prune_constant_branches(DISPATCH).expect("one branch and one switch are decided");
        assert!(!text.contains("call void @half_instance"), "{text}");
        assert!(text.contains("%7 = phi i32 [ 9, %2 ]\n"), "the arm of the block that went is gone:\n{text}");
        assert!(!text.contains("switch") && text.contains("  br label %9\n"), "{text}");
        assert!(text.contains("br i1 %10, label %11, label %12"), "a branch on an argument stays:\n{text}");
        assert!(text.contains("%13 = phi i32 [ 1, %9 ], [ 2, %11 ]\n"), "{text}");
        assert_eq!(prune_constant_branches(&text), None, "nothing is left to decide");
    }

    #[test]
    fn a_large_module_loses_the_instances_nothing_calls() {
        let large = format!("{DISPATCH}{}", "; padding padding padding padding\n".repeat(LARGE_MODULE_BYTES / 32));
        let text = prune_large_module(&large).expect("large and decided");
        assert!(!text.contains("@half_instance") && text.contains("define internal void @float_instance"));
        assert!(text.contains("air.static_init"), "the initializer stays for the emitter");
    }

    #[test]
    fn a_phi_keeps_one_arm_per_edge_and_reads_values_with_brackets() {
        let arms = phi_arms("[2 x i32] [ [i32 1, i32 2], %a ], [ zeroinitializer, %b ]").unwrap();
        assert_eq!(arms.iter().map(|a| (a.1.as_str(), a.2.as_str())).collect::<Vec<_>>(), [("[i32 1, i32 2]", "a"), ("zeroinitializer", "b")]);
        let arms = phi_arms("<2 x float> [ <float 1.0, float 2.0>, %3 ], [ %4, %5 ]").unwrap();
        assert_eq!(arms.len(), 2);
    }
}
