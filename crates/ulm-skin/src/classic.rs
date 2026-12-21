//! Classic `.wsz` parser. Archives are ZIP files of BMP sheets plus text sidecars.
//! Ulm never ships these skins; tests build synthetic archives in memory.

use crate::model::{
    Palette, PlaylistColors, RegionSet, Rgb, Skin, SkinKind, SkinMeta, SpriteSheet, VisColors,
};
use std::collections::HashMap;
use std::fs::File;
use std::io::Read;
use std::path::Path;
use zip::ZipArchive;

/// Classic skin parse failure.
#[derive(Debug, thiserror::Error)]
pub enum ClassicSkinError {
    /// Filesystem error.
    #[error("io error: {0}")]
    Io(#[from] std::io::Error),
    /// ZIP error.
    #[error("zip error: {0}")]
    Zip(#[from] zip::result::ZipError),
    /// Image decode error.
    #[error("image error: {0}")]
    Image(#[from] image::ImageError),
    /// Required sheet missing.
    #[error("classic skin is missing {0}")]
    Missing(&'static str),
    /// Text sidecar was malformed.
    #[error("invalid {file}: {reason}")]
    InvalidText {
        /// File name.
        file: &'static str,
        /// Why it failed.
        reason: String,
    },
}

const SPRITE_NAMES: &[&str] = &[
    "main.bmp",
    "cbuttons.bmp",
    "titlebar.bmp",
    "shufrep.bmp",
    "posbar.bmp",
    "volume.bmp",
    "balance.bmp",
    "monoster.bmp",
    "playpaus.bmp",
    "numbers.bmp",
    "nums_ex.bmp",
    "text.bmp",
    "eqmain.bmp",
    "eq_ex.bmp",
    "pledit.bmp",
    "video.bmp",
    "mb.bmp",
];

/// Load a `.wsz` (ZIP) archive from disk.
pub fn load_wsz(path: &Path) -> Result<Skin, ClassicSkinError> {
    let file = File::open(path)?;
    load_wsz_reader(
        file,
        path.file_stem()
            .and_then(|s| s.to_str())
            .unwrap_or("classic"),
    )
}

/// Load a classic skin from an already-extracted directory.
pub fn load_classic_dir(path: &Path) -> Result<Skin, ClassicSkinError> {
    let mut files: HashMap<String, Vec<u8>> = HashMap::new();
    collect_dir(path, &mut files)?;
    skin_from_files(
        files,
        path.file_name()
            .and_then(|s| s.to_str())
            .unwrap_or("classic"),
    )
}

/// Load from any ZIP reader. Used by tests with in-memory archives.
pub fn load_wsz_reader<R: Read + std::io::Seek>(
    reader: R,
    fallback_name: &str,
) -> Result<Skin, ClassicSkinError> {
    let mut archive = ZipArchive::new(reader)?;
    let mut files = HashMap::new();
    for i in 0..archive.len() {
        let mut entry = archive.by_index(i)?;
        if entry.is_dir() {
            continue;
        }
        let name = entry
            .name()
            .rsplit(['/', '\\'])
            .next()
            .unwrap_or(entry.name())
            .to_ascii_lowercase();
        let mut buf = Vec::new();
        entry.read_to_end(&mut buf)?;
        files.insert(name, buf);
    }
    skin_from_files(files, fallback_name)
}

fn collect_dir(path: &Path, files: &mut HashMap<String, Vec<u8>>) -> Result<(), ClassicSkinError> {
    for entry in std::fs::read_dir(path)? {
        let entry = entry?;
        let p = entry.path();
        if p.is_dir() {
            collect_dir(&p, files)?;
            continue;
        }
        if let Some(name) = p.file_name().and_then(|s| s.to_str()) {
            files.insert(name.to_ascii_lowercase(), std::fs::read(&p)?);
        }
    }
    Ok(())
}

fn skin_from_files(
    files: HashMap<String, Vec<u8>>,
    fallback_name: &str,
) -> Result<Skin, ClassicSkinError> {
    let mut sprites = HashMap::new();
    for name in SPRITE_NAMES {
        if let Some(bytes) = files.get(*name) {
            sprites.insert((*name).to_string(), decode_bmp(bytes)?);
        }
    }
    if !sprites.contains_key("main.bmp") {
        return Err(ClassicSkinError::Missing("main.bmp"));
    }

    let playlist = if let Some(bytes) = files.get("pledit.txt") {
        parse_pledit_txt(&decode_text(bytes))?
    } else {
        PlaylistColors::default()
    };
    let vis = if let Some(bytes) = files.get("viscolor.txt") {
        parse_viscolor_txt(&decode_text(bytes))?
    } else {
        VisColors::default()
    };
    let regions = if let Some(bytes) = files.get("region.txt") {
        parse_region_txt(&decode_text(bytes))?
    } else {
        RegionSet::default()
    };

    let palette = Palette {
        vis_bg: vis.colors[0],
        ok: vis.colors[18],
        canvas: sample_canvas(sprites.get("main.bmp")),
        ..Palette::default()
    };

    Ok(Skin {
        meta: SkinMeta {
            name: fallback_name.to_string(),
            author: String::new(),
            version: "classic".into(),
        },
        kind: SkinKind::Classic,
        palette,
        playlist,
        vis,
        regions,
        sprites,
    })
}

fn sample_canvas(main: Option<&SpriteSheet>) -> Rgb {
    main.and_then(|s| s.pixel(2, 2))
        .map(|p| Rgb::new(p[0], p[1], p[2]))
        .unwrap_or(Palette::default().canvas)
}

fn decode_bmp(bytes: &[u8]) -> Result<SpriteSheet, ClassicSkinError> {
    let img = image::load_from_memory_with_format(bytes, image::ImageFormat::Bmp)?.to_rgba8();
    Ok(SpriteSheet {
        width: img.width(),
        height: img.height(),
        rgba: img.into_raw(),
    })
}

fn decode_text(bytes: &[u8]) -> String {
    if let Ok(s) = std::str::from_utf8(bytes) {
        s.to_string()
    } else {
        bytes.iter().map(|&b| b as char).collect()
    }
}

/// Parse `pledit.txt`.
pub fn parse_pledit_txt(text: &str) -> Result<PlaylistColors, ClassicSkinError> {
    let mut colors = PlaylistColors::default();
    for raw in text.lines() {
        let line = raw.trim();
        if line.is_empty() || line.starts_with('[') || line.starts_with(';') {
            continue;
        }
        let Some((key, value)) = line.split_once('=') else {
            continue;
        };
        let key = key.trim();
        let value = value.trim();
        match key.to_ascii_lowercase().as_str() {
            "normal" => {
                colors.normal = parse_color("pledit.txt", value)?;
            }
            "current" => {
                colors.current = parse_color("pledit.txt", value)?;
            }
            "normalbg" => {
                colors.normal_bg = parse_color("pledit.txt", value)?;
            }
            "selectedbg" => {
                colors.selected_bg = parse_color("pledit.txt", value)?;
            }
            "font" => colors.font = value.to_string(),
            _ => {}
        }
    }
    Ok(colors)
}

/// Parse `viscolor.txt` (24 `R,G,B` lines). Extra lines are ignored; missing
/// lines keep the default table.
pub fn parse_viscolor_txt(text: &str) -> Result<VisColors, ClassicSkinError> {
    let mut vis = VisColors::default();
    let mut idx = 0usize;
    for raw in text.lines() {
        let line = raw.split("//").next().unwrap_or("").trim();
        if line.is_empty() {
            continue;
        }
        let parts: Vec<&str> = line.split([',', ' ']).filter(|s| !s.is_empty()).collect();
        if parts.len() < 3 {
            return Err(ClassicSkinError::InvalidText {
                file: "viscolor.txt",
                reason: format!("expected R,G,B on line {idx}"),
            });
        }
        let parse = |s: &str| {
            s.parse::<u8>().map_err(|_| ClassicSkinError::InvalidText {
                file: "viscolor.txt",
                reason: format!("invalid channel {s}"),
            })
        };
        if idx < 24 {
            vis.colors[idx] = Rgb::new(parse(parts[0])?, parse(parts[1])?, parse(parts[2])?);
        }
        idx += 1;
    }
    if idx == 0 {
        return Err(ClassicSkinError::InvalidText {
            file: "viscolor.txt",
            reason: "no colours found".into(),
        });
    }
    Ok(vis)
}

/// Parse `region.txt` window polygons.
pub fn parse_region_txt(text: &str) -> Result<RegionSet, ClassicSkinError> {
    let mut set = RegionSet::default();
    let mut current = String::from("Normal");
    let mut pending_points: Option<usize> = None;
    let mut point_list: Option<String> = None;

    let flush = |set: &mut RegionSet,
                 current: &str,
                 pending_points: &mut Option<usize>,
                 point_list: &mut Option<String>|
     -> Result<(), ClassicSkinError> {
        if let (Some(n), Some(list)) = (*pending_points, point_list.take()) {
            let nums: Result<Vec<i32>, _> = list
                .split(|c: char| c == ',' || c.is_whitespace())
                .filter(|s| !s.is_empty())
                .map(|s| s.parse::<i32>())
                .collect();
            let nums = nums.map_err(|_| ClassicSkinError::InvalidText {
                file: "region.txt",
                reason: "PointList contains a non-integer".into(),
            })?;
            if nums.len() < n * 2 {
                return Err(ClassicSkinError::InvalidText {
                    file: "region.txt",
                    reason: format!("PointList shorter than NumPoints={n}"),
                });
            }
            let mut poly = Vec::new();
            for i in 0..n {
                poly.push((nums[i * 2], nums[i * 2 + 1]));
            }
            set.regions
                .entry(current.to_string())
                .or_default()
                .push(poly);
        }
        *pending_points = None;
        Ok(())
    };

    for raw in text.lines() {
        let line = raw.trim();
        if line.is_empty() || line.starts_with(';') {
            continue;
        }
        if line.starts_with('[') && line.ends_with(']') {
            flush(&mut set, &current, &mut pending_points, &mut point_list)?;
            current = line[1..line.len() - 1].to_string();
            continue;
        }
        let Some((key, value)) = line.split_once('=') else {
            continue;
        };
        match key.trim().to_ascii_lowercase().as_str() {
            "numpoints" => {
                flush(&mut set, &current, &mut pending_points, &mut point_list)?;
                pending_points =
                    Some(
                        value
                            .trim()
                            .parse()
                            .map_err(|_| ClassicSkinError::InvalidText {
                                file: "region.txt",
                                reason: "NumPoints is not an integer".into(),
                            })?,
                    );
            }
            "pointlist" => {
                point_list = Some(value.trim().to_string());
                flush(&mut set, &current, &mut pending_points, &mut point_list)?;
            }
            _ => {}
        }
    }
    flush(&mut set, &current, &mut pending_points, &mut point_list)?;
    Ok(set)
}

fn parse_color(file: &'static str, value: &str) -> Result<Rgb, ClassicSkinError> {
    Rgb::parse_hex(value).ok_or_else(|| ClassicSkinError::InvalidText {
        file,
        reason: format!("invalid colour {value}"),
    })
}

/// Build a synthetic classic archive for tests. Sheets are original flat colours.
#[cfg(test)]
pub fn write_synthetic_wsz(path: &Path) -> Result<(), ClassicSkinError> {
    use std::io::Write;
    use zip::write::SimpleFileOptions;
    use zip::ZipWriter;

    let file = File::create(path)?;
    let mut zip = ZipWriter::new(file);
    let opts = SimpleFileOptions::default().compression_method(zip::CompressionMethod::Stored);

    let sheets: &[(&str, u32, u32, Rgb)] = &[
        ("main.bmp", 275, 116, Rgb::new(0x40, 0x44, 0x48)),
        ("cbuttons.bmp", 136, 36, Rgb::new(0xD9, 0x78, 0x2E)),
        ("titlebar.bmp", 344, 87, Rgb::new(0x2A, 0x29, 0x26)),
        ("shufrep.bmp", 92, 85, Rgb::new(0x3D, 0x8A, 0x58)),
        ("posbar.bmp", 307, 10, Rgb::new(0x6B, 0x67, 0x5F)),
        ("volume.bmp", 68, 433, Rgb::new(0x3D, 0x8A, 0x58)),
        ("balance.bmp", 38, 433, Rgb::new(0x3D, 0x8A, 0x58)),
        ("monoster.bmp", 56, 24, Rgb::new(0xC8, 0xC3, 0xB8)),
        ("playpaus.bmp", 42, 9, Rgb::new(0xD9, 0x78, 0x2E)),
        ("numbers.bmp", 99, 13, Rgb::new(0x3D, 0x8A, 0x58)),
        ("text.bmp", 155, 18, Rgb::new(0xC8, 0xC3, 0xB8)),
        ("eqmain.bmp", 275, 315, Rgb::new(0x40, 0x44, 0x48)),
        ("pledit.bmp", 280, 186, Rgb::new(0x2A, 0x29, 0x26)),
    ];
    for (name, w, h, color) in sheets {
        zip.start_file(*name, opts)?;
        zip.write_all(&encode_bmp_rgb(*w, *h, *color))?;
    }
    zip.start_file("pledit.txt", opts)?;
    zip.write_all(
        b"[Text]\nNormal=#C8C4BA\nCurrent=#FFFFFF\nNormalBG=#1E1E1C\nSelectedBG=#3D8A58\nFont=Ulm Sans\n",
    )?;
    zip.start_file("viscolor.txt", opts)?;
    let mut vis = String::new();
    for i in 0..24 {
        vis.push_str(&format!("{},{},{}\n", i * 8, 40 + i, 30 + i));
    }
    zip.write_all(vis.as_bytes())?;
    zip.start_file("region.txt", opts)?;
    zip.write_all(b"[Normal]\nNumPoints=4\nPointList=0,0,275,0,275,116,0,116\n")?;
    zip.finish()?;
    Ok(())
}

/// Encode an uncompressed 24-bit BMP. Used by tests and synthetic fixtures.
#[cfg(test)]
pub fn encode_bmp_rgb(width: u32, height: u32, color: Rgb) -> Vec<u8> {
    let row_stride = (width * 3).div_ceil(4) * 4;
    let pixel_bytes = row_stride * height;
    let file_size = 54 + pixel_bytes;
    let mut out = Vec::with_capacity(file_size as usize);
    out.extend_from_slice(b"BM");
    out.extend_from_slice(&file_size.to_le_bytes());
    out.extend_from_slice(&0u32.to_le_bytes());
    out.extend_from_slice(&54u32.to_le_bytes());
    out.extend_from_slice(&40u32.to_le_bytes());
    out.extend_from_slice(&width.to_le_bytes());
    out.extend_from_slice(&height.to_le_bytes());
    out.extend_from_slice(&1u16.to_le_bytes());
    out.extend_from_slice(&24u16.to_le_bytes());
    out.extend_from_slice(&0u32.to_le_bytes());
    out.extend_from_slice(&pixel_bytes.to_le_bytes());
    out.extend_from_slice(&2835u32.to_le_bytes());
    out.extend_from_slice(&2835u32.to_le_bytes());
    out.extend_from_slice(&0u32.to_le_bytes());
    out.extend_from_slice(&0u32.to_le_bytes());
    let pad = (row_stride - width * 3) as usize;
    for _ in 0..height {
        for _ in 0..width {
            out.push(color.b);
            out.push(color.g);
            out.push(color.r);
        }
        out.extend(std::iter::repeat_n(0, pad));
    }
    out
}

/// In-memory ZIP helper for unit tests.
#[cfg(test)]
pub fn synthetic_wsz_bytes() -> Result<Vec<u8>, ClassicSkinError> {
    let dir = std::env::temp_dir().join(format!("ulm-synth-{}.wsz", std::process::id()));
    write_synthetic_wsz(&dir)?;
    let bytes = std::fs::read(&dir)?;
    let _ = std::fs::remove_file(&dir);
    Ok(bytes)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Cursor;

    #[test]
    fn parse_pledit_colors() {
        let text = "[Text]\nNormal=#112233\nCurrent=#AABBCC\nNormalBG=#000000\nSelectedBG=#0000FF\nFont=Tahoma\n";
        let c = parse_pledit_txt(text).unwrap();
        assert_eq!(c.normal, Rgb::new(0x11, 0x22, 0x33));
        assert_eq!(c.current, Rgb::new(0xAA, 0xBB, 0xCC));
        assert_eq!(c.font, "Tahoma");
    }

    #[test]
    fn parse_viscolor_twenty_four() {
        let mut text = String::new();
        for i in 0..24 {
            text.push_str(&format!("{i},{i},{i} // idx {i}\n"));
        }
        let vis = parse_viscolor_txt(&text).unwrap();
        assert_eq!(vis.colors[0], Rgb::new(0, 0, 0));
        assert_eq!(vis.colors[23], Rgb::new(23, 23, 23));
    }

    #[test]
    fn parse_region_polygon() {
        let text = "[Normal]\nNumPoints=4\nPointList=0,0,275,0,275,116,0,116\n[WindowShade]\nNumPoints=4\nPointList=0,0,275,0,275,14,0,14\n";
        let regions = parse_region_txt(text).unwrap();
        assert_eq!(regions.regions["Normal"][0].len(), 4);
        assert_eq!(regions.regions["WindowShade"][0][2], (275, 14));
    }

    #[test]
    fn load_synthetic_wsz() {
        let bytes = synthetic_wsz_bytes().unwrap();
        let skin = load_wsz_reader(Cursor::new(bytes), "synthetic").unwrap();
        assert_eq!(skin.kind, SkinKind::Classic);
        let main = skin.sprite("MAIN.BMP").unwrap();
        assert_eq!(main.width, 275);
        assert_eq!(main.height, 116);
        assert_eq!(skin.playlist.selected_bg, Rgb::new(0x3D, 0x8A, 0x58));
        assert_eq!(skin.vis.colors[3], Rgb::new(24, 43, 33));
        assert!(skin.regions.regions.contains_key("Normal"));
    }

    #[test]
    fn missing_main_bmp_is_an_error() {
        let mut buf = Cursor::new(Vec::new());
        {
            use std::io::Write;
            use zip::write::SimpleFileOptions;
            use zip::ZipWriter;
            let mut zip = ZipWriter::new(&mut buf);
            zip.start_file("pledit.txt", SimpleFileOptions::default())
                .unwrap();
            zip.write_all(b"[Text]\n").unwrap();
            zip.finish().unwrap();
        }
        buf.set_position(0);
        let err = load_wsz_reader(buf, "empty").unwrap_err();
        match err {
            ClassicSkinError::Missing("main.bmp") => {}
            other => panic!("unexpected {other:?}"),
        }
    }
}
