// Preserve every saved result. Fill only missing numeric results in the
// temporary OOXML passed to the renderer, retaining all layout and style data.
use ironcalc::{base::cell::CellValue, base::Model, import::load_from_xlsx};
use roxmltree::Document;
use std::{cell::OnceCell, collections::HashMap, fs::File, io::Read, path::Path};
use zip::ZipArchive;

#[derive(Default)]
pub struct Formulas {
    model: OnceCell<Option<Model<'static>>>,
    sheets: HashMap<String, String>,
}

fn part(archive: &mut ZipArchive<File>, path: &str) -> Option<String> {
    let mut data = String::new();
    archive
        .by_name(path)
        .ok()?
        .take(2_000_000)
        .read_to_string(&mut data)
        .ok()?;
    Some(data)
}

impl Formulas {
    pub fn new(archive: &mut ZipArchive<File>) -> Option<Self> {
        let workbook = part(archive, "xl/workbook.xml")?;
        let rels = part(archive, "xl/_rels/workbook.xml.rels")?;
        let rels = Document::parse(&rels).ok()?;
        let targets: HashMap<_, _> = rels
            .descendants()
            .filter(|n| n.has_tag_name("Relationship"))
            .filter_map(|n| Some((n.attribute("Id")?, n.attribute("Target")?)))
            .collect();
        let mut sheets = HashMap::new();
        for sheet in Document::parse(&workbook)
            .ok()?
            .descendants()
            .filter(|n| n.has_tag_name("sheet"))
        {
            let id = sheet.attributes().find(|a| a.name() == "id")?.value();
            let target = targets.get(id)?;
            let path = target
                .strip_prefix('/')
                .map(str::to_owned)
                .unwrap_or_else(|| format!("xl/{target}"));
            sheets.insert(path, sheet.attribute("name")?.to_owned());
        }
        Some(Self {
            sheets,
            ..Self::default()
        })
    }

    pub fn number(&self, path: &Path, sheet: &str, col: u32, row: u32) -> Option<f64> {
        let book = self
            .model
            .get_or_init(|| {
                // Optional enhancement. Fall back to the document's own data on an import failure.
                std::panic::catch_unwind(|| {
                    let mut book = load_from_xlsx(path.to_str()?, "en", "UTC", "en").ok()?;
                    book.evaluate();
                    Some(book)
                })
                .ok()
                .flatten()
            })
            .as_ref()?;
        let index = book
            .workbook
            .worksheets
            .iter()
            .position(|s| s.name == sheet)?;
        match book
            .get_cell_value_by_index(index as u32, row as i32, col as i32)
            .ok()?
        {
            CellValue::Number(v) if v.is_finite() => Some(v),
            _ => None,
        }
    }

    pub fn fill(&self, path: &Path, part: &str, xml: &str) -> Option<String> {
        let sheet = self.sheets.get(part)?;
        if !xml.contains("<f") {
            return None;
        }
        let tree = Document::parse(xml).ok()?;
        let mut output = String::new();
        let mut offset = 0;
        for cell in tree.descendants().filter(|c| c.has_tag_name("c")) {
            if !matches!(cell.attribute("t"), None | Some("n")) {
                continue;
            }
            let Some(formula) = cell.children().find(|n| n.has_tag_name("f")) else {
                continue;
            };
            let Some(expression) = formula.text() else {
                continue;
            };
            if expression.contains(['[', ']']) || expression.is_empty() {
                continue;
            }
            let value = cell.children().find(|n| n.has_tag_name("v"));
            if value
                .and_then(|v| v.text())
                .is_some_and(|v| !v.trim().is_empty())
            {
                continue;
            }
            let Some((x, y)) = cell.attribute("r").and_then(crate::chart_cache::cell) else {
                continue;
            };
            let Some(number) = self.number(path, sheet, x, y) else {
                continue;
            };
            let at = formula.range().end;
            let range = value.map(|v| v.range()).unwrap_or(at..at);
            if range.start < offset {
                return None;
            }
            output.push_str(&xml[offset..range.start]);
            output.push_str(&format!("<v>{number}</v>"));
            offset = range.end;
        }
        if offset == 0 {
            return None;
        }
        output.push_str(&xml[offset..]);
        Some(output)
    }
}
