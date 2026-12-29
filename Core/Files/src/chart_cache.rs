// Some XLSX writers store chart references without a display cache. Resolve
// simple local ranges only. Never follow external links.
use roxmltree::Node;
use std::cell::OnceCell;
use std::fmt::Write;
use std::path::Path;
use umya_spreadsheet::{reader::xlsx, Spreadsheet};

#[derive(Default)]
pub struct ChartCache {
    pub formulas: crate::formulas::Formulas,
    book: OnceCell<Option<Spreadsheet>>,
    points: usize,
    bytes: usize,
}

pub fn cell(reference: &str) -> Option<(u32, u32)> {
    let name = reference.replace('$', "").to_ascii_uppercase();
    let index = name.find(|c: char| c.is_ascii_digit())?;
    let (letters, digits) = name.split_at(index);
    if letters.len() > 3 || !letters.bytes().all(|c| c.is_ascii_uppercase()) {
        return None;
    }
    let col = letters
        .bytes()
        .fold(0u32, |v, c| v * 26 + (c - b'A' + 1) as u32);
    let row = digits.parse().ok()?;
    ((1..=16384).contains(&col) && (1..=1048576).contains(&row)).then_some((col, row))
}

impl ChartCache {
    pub fn resolve(&mut self, path: &Path, formula: Node<'_, '_>) -> Option<String> {
        let reference = formula.parent_element()?;
        let kind = match reference.tag_name().name() {
            "numRef" => "numCache",
            "strRef" => "strCache",
            _ => return None,
        };
        if reference.children().any(|n| n.has_tag_name(kind)) {
            return None;
        }
        let (name, range) = formula.text()?.rsplit_once('!')?;
        if name.contains(['[', ']', ':']) {
            return None;
        }
        let name = name
            .strip_prefix('\'')
            .and_then(|s| s.strip_suffix('\''))
            .unwrap_or(name)
            .replace("''", "'");
        let (start, end) = range.split_once(':').unwrap_or((range, range));
        let ((x, y), (right, bottom)) = (cell(start)?, cell(end)?);
        if (x != right && y != bottom) || right < x || bottom < y {
            return None;
        }
        let count = (right - x) + (bottom - y) + 1;
        self.points += count as usize;
        if self.points > 100_000 || self.bytes >= 8_000_000 {
            return None;
        }
        let book = self.book.get_or_init(|| xlsx::read(path).ok()).as_ref()?;
        let sheet = book.get_sheet_by_name(&name)?;
        let mut xml = format!(
            r#"<{kind} xmlns="http://schemas.openxmlformats.org/drawingml/2006/chart"><ptCount val="{count}"/>"#
        );
        let numeric = kind == "numCache" && !reference.parent_element()?.has_tag_name("cat");
        let mut found = false;
        for i in 0..count {
            let (col, row) = ((x + i).min(right), (y + i).min(bottom));
            let Some(c) = sheet.get_cell((col, row)) else {
                continue;
            };
            let mut value = c.get_value();
            if value.is_empty() && c.get_cell_value().is_formula() {
                if let Some(v) = self.formulas.number(path, &name, col, row) {
                    value = v.to_string().into();
                }
            }
            if value.is_empty() || (numeric && !value.parse::<f64>().is_ok_and(f64::is_finite)) {
                continue;
            }
            let escaped = value
                .replace('&', "&amp;")
                .replace('<', "&lt;")
                .replace('>', "&gt;");
            self.bytes += escaped.len() + 48;
            if self.bytes > 8_000_000 {
                return None;
            }
            write!(xml, r#"<pt idx="{i}"><v>{escaped}</v></pt>"#).ok()?;
            found = true;
        }
        write!(xml, "</{kind}>").ok()?;
        found.then_some(xml)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn local_cell_bounds() {
        assert_eq!(cell("$XFD$1048576"), Some((16384, 1048576)));
        for invalid in ["A0", "XFE1", "A1048577", "AA", "1", "A1+B2", "A1:B2"] {
            assert!(cell(invalid).is_none());
        }
    }
}
