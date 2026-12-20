// Print "line col scope-stack" for each non-space char, using bat's cached syntax set.
use syntect::parsing::{ParseState, ScopeStack, SyntaxSet};
use syntect::dumps::from_dump_file;
use syntect::easy::ScopeRangeIterator;
fn main() {
    let args: Vec<String> = std::env::args().collect();
    let ss: SyntaxSet = from_dump_file(&args[1]).or_else(|_| syntect::dumps::from_uncompressed_dump_file(&args[1])).expect("load syntaxes");
    let path = &args[2];
    let text = std::fs::read_to_string(path).unwrap();
    let syntax = ss.find_syntax_for_file(path).unwrap().or_else(|| ss.find_syntax_by_first_line(&text)).unwrap_or_else(|| ss.find_syntax_plain_text());
    let mut state = ParseState::new(syntax);
    let mut stack = ScopeStack::new();
    for (ln, line) in syntect::util::LinesWithEndings::from(&text).enumerate() {
        let ops = state.parse_line(line, &ss).unwrap();
        for (range, op) in ScopeRangeIterator::new(&ops, line) {
            stack.apply(op).unwrap();
            for c in range.clone() {
                let ch = &line[c..c + 1];
                if !ch.trim().is_empty() {
                    let s: Vec<String> = stack.as_slice().iter().map(|x| x.build_string()).collect();
                    println!("{} {} {}", ln + 1, c, s.join(" "));
                }
            }
        }
    }
}
