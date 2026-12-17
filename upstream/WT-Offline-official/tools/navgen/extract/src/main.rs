use std::collections::{HashMap, HashSet};
use std::fs::{self, File};
use std::io::{BufWriter, Write};
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::{bail, Context, Result};
use serde::{Deserialize, Serialize};
use wt_formats::grp::GrpPack;
use wt_unpack::blk::{self, Value};
use wt_unpack::collision::{Collision, CollisionNode, NodeKind, COLLISION};
use wt_unpack::level::{Heightmap, Level};
use wt_unpack::rendinst::ResourceIndex;
use wt_unpack::vromfs::Vromfs;

mod phys_map;

const WTO_GEO_MAGIC: &[u8; 8] = b"WTOGEO\0\x01";
const WTO_GEO_VERSION: u32 = 3;
const WTO_GEO_FLAG_ROAD_MASK: u32 = 1;
const WTO_GEO_FLAG_DOWNHILL_LINKS: u32 = 2;

const OBS_HARD_SOLID: u8 = 0;
const OBS_BRIDGE_DECK: u8 = 1;
const OBS_CRUSHABLE: u8 = 2;
const OBS_TREE_THICK: u8 = 3;
const OBS_TREE_THIN: u8 = 4;
const OBS_HARD_NO_COVER: u8 = 5;
const OBS_PLATFORM: u8 = 6;
const OBS_PLATFORM_NO_COVER: u8 = 7;

#[derive(Debug, Deserialize)]
struct LevelPois {
    level: String,
    #[serde(rename = "levelPath")]
    level_path: String,
    #[serde(rename = "boundsMin")]
    bounds_min: [f32; 2],
    #[serde(rename = "boundsMax")]
    bounds_max: [f32; 2],
    #[serde(rename = "coverBake", default)]
    cover: CoverBakeInput,
    #[serde(rename = "navBake")]
    nav: NavBakeInput,
    #[serde(rename = "mapBake", default)]
    map: MapBakeInput,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct NavBakeInput {
    crushable_max_impulse: f32,
    crushable_max_ri_extra_hp: f32,
}

#[derive(Debug, Default, Deserialize)]
struct CoverBakeInput {
    #[serde(rename = "excludedCoverRendinst", default)]
    excluded_rendinst: Vec<String>,
}

#[derive(Debug, Default, Deserialize)]
#[serde(default, rename_all = "camelCase")]
struct MapBakeInput {
    road_materials: Vec<String>,
    walkable_rendinst: Vec<String>,
    downhill_links: Vec<DownhillLink>,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct DownhillLink {
    from: [f32; 3],
    to: [f32; 3],
    radius_m: f32,
    width_tiers: Vec<u32>,
}

impl DownhillLink {
    fn write(&self, out: &mut impl Write) -> Result<()> {
        let mut mask = 0u32;
        for &tier in &self.width_tiers {
            if tier >= 3 {
                bail!("invalid downhill width tier {tier}");
            }
            mask |= 1 << tier;
        }
        if mask == 0 || self.from[1] <= self.to[1] || self.radius_m <= 0.0 ||
            !self.radius_m.is_finite() || !self.from.iter().chain(&self.to).all(|v| v.is_finite())
        {
            bail!("invalid downhill link {:?} -> {:?}", self.from, self.to);
        }
        for &value in self.from.iter().chain(&self.to) {
            out.write_all(&value.to_le_bytes())?;
        }
        out.write_all(&self.radius_m.to_le_bytes())?;
        out.write_all(&mask.to_le_bytes())?;
        Ok(())
    }
}

#[derive(Debug, Clone)]
struct PoolMeta {
    is_bridge: bool,
    is_crushable: bool,
    is_soft_foliage: bool,
}

#[derive(Debug)]
struct CachedCollision {
    max_radius: f32,
    tris: Vec<([f32; 3], [f32; 3], [f32; 3], u8)>,
}

struct Args {
    game: PathBuf,
    pois: PathBuf,
    out: PathBuf,
    report: Option<PathBuf>,
}

fn parse_args() -> Result<Args> {
    let mut game: Option<PathBuf> = None;
    let mut pois: Option<PathBuf> = None;
    let mut out: Option<PathBuf> = None;
    let mut report: Option<PathBuf> = None;
    let mut args = std::env::args().skip(1);
    while let Some(a) = args.next() {
        match a.as_str() {
            "--game" => game = args.next().map(PathBuf::from),
            "--pois" => pois = args.next().map(PathBuf::from),
            "--out" => out = args.next().map(PathBuf::from),
            "--report" => report = args.next().map(PathBuf::from),
            other => bail!("unknown argument: {other}"),
        }
    }
    Ok(Args {
        game: game.context("missing --game <clientDir>")?,
        pois: pois.context("missing --pois <level.pois.json>")?,
        out: out.context("missing --out <level.wtogeo>")?,
        report,
    })
}

/// Development report: what the extractor found and how it classified it.
#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct ExtractReport {
    level: String,
    ground_materials: Vec<MaterialReport>,
    pools: Vec<PoolReport>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct MaterialReport {
    name: String,
    road: bool,
    share: f64,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct PoolReport {
    name: String,
    instances: usize,
    class: &'static str,
    #[serde(skip_serializing_if = "Option::is_none")]
    destruction_impulse: Option<f32>,
    #[serde(skip_serializing_if = "Option::is_none")]
    ri_extra_hp: Option<f32>,
    #[serde(skip_serializing_if = "Option::is_none")]
    collision_size: Option<[f32; 3]>,
}

/// Stock damage data for one placed object from `config/rendinst_dmg.blk`. Plain rendinst are
/// listed in `dmg` blocks by `name`; riExtra objects are blocks named after the object under `riExtra`.
#[derive(Debug, Default, Clone)]
struct DamageInfo {
    destruction_impulse: Option<f32>,
    immortal: bool,
    ri_extra_hp: Option<f32>,
}

impl DamageInfo {
    /// Whether a moving tank knocks the object down, or `None` when the stock data does not say.
    fn crushable(&self, nav: &NavBakeInput) -> Option<bool> {
        if let Some(impulse) = self.destruction_impulse.filter(|v| *v > 0.0) {
            return Some(impulse <= nav.crushable_max_impulse);
        }
        if self.immortal {
            return Some(false);
        }
        self.ri_extra_hp.filter(|v| *v > 0.0).map(|hp| hp <= nav.crushable_max_ri_extra_hp)
    }
}

struct AcesMeta {
    water_level: f32,
    /// Lowercase object name -> stock damage data.
    damage: HashMap<String, DamageInfo>,
}

fn blk_number(value: &Value) -> Option<f32> {
    match value {
        Value::Real(x) => Some(*x),
        Value::Int(x) => Some(*x as f32),
        _ => None,
    }
}

fn read_aces_meta(game: &Path, level_name: &str) -> AcesMeta {
    let mut meta = AcesMeta { water_level: -1.0e6, damage: HashMap::new() };
    let aces_path = game.join("aces.vromfs.bin");
    let Ok(raw) = fs::read(&aces_path) else { return meta; };
    let Ok(arc) = Vromfs::parse(&raw) else { return meta; };
    let shared = arc
        .files
        .iter()
        .find(|f| f.name == wt_unpack::vromfs::SHARED_NAMEMAP_NAME)
        .and_then(|nm| blk::SharedContext::from_namemap(&nm.data).ok())
        .map(|(mut ctx, dict_name)| {
            if let Some(df) = arc.files.iter().find(|f| f.name.eq_ignore_ascii_case(&dict_name)) {
                ctx.dict = Some(df.data.clone());
            }
            ctx
        });

    let target = format!("levels/{}.blk", level_name.to_lowercase());
    if let Some(entry) = arc.files.iter().find(|f| f.name.eq_ignore_ascii_case(&target)) {
        if let Ok(doc) = blk::parse(&entry.data, shared.as_ref()) {
            for (name, value) in &doc.params {
                if name.eq_ignore_ascii_case("water_level") {
                    match value {
                        Value::Real(v) => meta.water_level = *v,
                        Value::Int(v) => meta.water_level = *v as f32,
                        _ => {}
                    }
                }
            }
        }
    }

    if let Some(dmg_entry) = arc.files.iter().find(|f| f.name.eq_ignore_ascii_case("config/rendinst_dmg.blk")) {
        if let Ok(doc) = blk::parse(&dmg_entry.data, shared.as_ref()) {
            for b in &doc.blocks {
                if b.name.eq_ignore_ascii_case("riExtra") {
                    for entry in &b.blocks {
                        let info = meta.damage.entry(entry.name.to_lowercase()).or_default();
                        for (k, v) in &entry.params {
                            if k.eq_ignore_ascii_case("destructionImpulse") {
                                info.destruction_impulse = blk_number(v).or(info.destruction_impulse);
                            } else if k.eq_ignore_ascii_case("hp") {
                                info.ri_extra_hp = blk_number(v);
                            }
                        }
                    }
                    continue;
                }
                let mut rname: Option<&str> = None;
                let mut impulse: Option<f32> = None;
                let mut immortal = false;
                for (k, v) in &b.params {
                    if k.eq_ignore_ascii_case("name") {
                        if let Value::Str(s) = v { rname = Some(s.as_str()); }
                    } else if k.eq_ignore_ascii_case("destructionImpulse") {
                        impulse = blk_number(v);
                    } else if k.eq_ignore_ascii_case("immortal") {
                        immortal = matches!(v, Value::Bool(true));
                    }
                }
                if let Some(n) = rname {
                    let info = meta.damage.entry(n.to_lowercase()).or_default();
                    info.destruction_impulse = impulse.or(info.destruction_impulse);
                    info.immortal |= immortal;
                }
            }
        }
    }
    meta
}

fn classify_pool(name: &str, damage: Option<&DamageInfo>, nav: &NavBakeInput) -> PoolMeta {
    let lower = name.to_lowercase();
    let is_bridge = lower.contains("bridge")
        || lower.contains("viaduct")
        || lower.contains("overpass")
        || lower.contains("pontoon")
        || lower.contains("jetty")
        || lower.contains("pier");

    let always_hard = lower.contains("rock")
        || lower.contains("cliff")
        || lower.contains("bunker")
        || lower.contains("house")
        || lower.contains("building")
        || lower.contains("castle")
        || lower.contains("tower")
        || lower.contains("church")
        || lower.contains("factory")
        || lower.contains("hangar")
        || lower.contains("wagon")
        || lower.contains("train")
        || lower.contains("locomotive")
        || lower.contains("container")
        || lower.contains("tank_wreck")
        || is_bridge;

    // Stock damage data decides when it exists; model names are only a fallback.
    let stock_crushable = if is_bridge { None } else { damage.and_then(|d| d.crushable(nav)) };

    let is_soft_foliage = !always_hard
        && (lower.starts_with("bush_")
            || lower.contains("_bush_")
            || lower.starts_with("shrub_")
            || lower.contains("_shrub_")
            || lower.contains("grass")
            || lower.contains("reed")
            || lower.contains("flower")
            || lower.contains("fern"));

    // Stock War Thunder physics: low destructionImpulse or low riExtra hp means a moving tank
    // knocks the object down (wooden and dry-stone fences, lamp posts, sheds, small trees).
    let is_crushable = match stock_crushable {
        Some(crushable) => crushable,
        None => {
            !always_hard
                && (lower.contains("fence_wood")
                    || lower.contains("wooden_fence")
                    || lower.contains("stone_fence")
                    || lower.contains("hedge")
                    || lower.contains("sign_")
                    || lower.contains("bench")
                    || lower.contains("hay")
                    || lower.contains("lamp")
                    || lower.contains("lantern")
                    || lower.contains("streetlight")
                    || lower.contains("pole")
                    || lower.contains("railing"))
        }
    };

    PoolMeta { is_bridge, is_crushable, is_soft_foliage }
}

fn transform_point(tm: &[[f32; 3]; 4], p: [f32; 3]) -> [f32; 3] {
    [
        tm[0][0] * p[0] + tm[1][0] * p[1] + tm[2][0] * p[2] + tm[3][0],
        tm[0][1] * p[0] + tm[1][1] * p[1] + tm[2][1] * p[2] + tm[3][1],
        tm[0][2] * p[0] + tm[1][2] * p[1] + tm[2][2] * p[2] + tm[3][2],
    ]
}

fn det3(tm: &[[f32; 3]; 4]) -> f32 {
    let [a, b, c] = [tm[0], tm[1], tm[2]];
    a[0] * (b[1] * c[2] - b[2] * c[1]) - a[1] * (b[0] * c[2] - b[2] * c[0])
        + a[2] * (b[0] * c[1] - b[1] * c[0])
}

fn box_tris(n: &CollisionNode) -> Vec<([f32; 3], [f32; 3], [f32; 3])> {
    let [lo, hi] = n.bbox;
    let c = |i: usize| {
        n.to_object([
            if i & 1 == 0 { lo[0] } else { hi[0] },
            if i & 2 == 0 { lo[1] } else { hi[1] },
            if i & 4 == 0 { lo[2] } else { hi[2] },
        ])
    };
    let pts: Vec<[f32; 3]> = (0..8).map(c).collect();
    let quads = [[0, 2, 3, 1], [4, 5, 7, 6], [0, 1, 5, 4], [2, 6, 7, 3], [0, 4, 6, 2], [1, 3, 7, 5]];
    let mut tris = Vec::with_capacity(12);
    for q in quads {
        tris.push((pts[q[0]], pts[q[1]], pts[q[2]]));
        tris.push((pts[q[0]], pts[q[2]], pts[q[3]]));
    }
    tris
}

fn capsule_tris(a: [f32; 3], b: [f32; 3], r: f32) -> Vec<([f32; 3], [f32; 3], [f32; 3])> {
    let dx = b[0] - a[0];
    let dy = b[1] - a[1];
    let dz = b[2] - a[2];
    let len = (dx * dx + dy * dy + dz * dz).sqrt();
    let axis = if len > 1e-4 { [dx / len, dy / len, dz / len] } else { [0.0, 1.0, 0.0] };
    let up = if axis[1].abs() < 0.9 { [0.0, 1.0, 0.0] } else { [1.0, 0.0, 0.0] };
    let cross = |u: [f32; 3], v: [f32; 3]| {
        [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]]
    };
    let norm = |v: [f32; 3]| {
        let l = (v[0] * v[0] + v[1] * v[1] + v[2] * v[2]).sqrt().max(1e-6);
        [v[0] / l, v[1] / l, v[2] / l]
    };
    let u = norm(cross(axis, up));
    let v = norm(cross(axis, u));

    let segs = 6usize;
    let mut ring_a = Vec::with_capacity(segs);
    let mut ring_b = Vec::with_capacity(segs);
    for i in 0..segs {
        let ang = (i as f32) * std::f32::consts::TAU / (segs as f32);
        let (ca, sa) = (ang.cos() * r, ang.sin() * r);
        let off = [u[0] * ca + v[0] * sa, u[1] * ca + v[1] * sa, u[2] * ca + v[2] * sa];
        ring_a.push([a[0] + off[0], a[1] + off[1], a[2] + off[2]]);
        ring_b.push([b[0] + off[0], b[1] + off[1], b[2] + off[2]]);
    }
    let mut tris = Vec::with_capacity(segs * 2);
    for i in 0..segs {
        let j = (i + 1) % segs;
        tris.push((ring_a[i], ring_a[j], ring_b[j]));
        tris.push((ring_a[i], ring_b[j], ring_b[i]));
    }
    tris
}

fn tri_normal_y(a: [f32; 3], b: [f32; 3], c: [f32; 3]) -> f32 {
    let e1 = [b[0] - a[0], b[1] - a[1], b[2] - a[2]];
    let e2 = [c[0] - a[0], c[1] - a[1], c[2] - a[2]];
    let nx = e1[1] * e2[2] - e1[2] * e2[1];
    let ny = e1[2] * e2[0] - e1[0] * e2[2];
    let nz = e1[0] * e2[1] - e1[1] * e2[0];
    let len = (nx * nx + ny * ny + nz * nz).sqrt();
    if len > 1e-6 { (ny / len).abs() } else { 0.0 }
}

fn build_cached_collision(c: &Collision, meta: &PoolMeta, cover_allowed: bool, platform: bool) -> Option<CachedCollision> {
    if meta.is_soft_foliage {
        return None;
    }
    let mut tris = Vec::new();
    for n in &c.nodes {
        // Vehicles only collide with physics_collidable nodes (behavior bit 1).
        if !n.physics_collidable() {
            continue;
        }
        let mat_soft = !n.materials.is_empty()
            && n.materials.iter().all(|m| {
                let ml = m.to_lowercase();
                ml.contains("bush") || ml.contains("foliage") || ml.contains("leaves") || ml.contains("glass")
            });
        if mat_soft {
            continue;
        }
        let scale = det3(&n.tm).abs().cbrt();
        let hard_class = if cover_allowed && n.traceable() { OBS_HARD_SOLID } else { OBS_HARD_NO_COVER };
        let obstacle_class = |a, b, c| {
            if platform {
                if hard_class == OBS_HARD_SOLID { OBS_PLATFORM } else { OBS_PLATFORM_NO_COVER }
            } else if meta.is_bridge && tri_normal_y(a, b, c) >= 0.72 {
                OBS_BRIDGE_DECK
            } else if meta.is_crushable {
                OBS_CRUSHABLE
            } else {
                hard_class
            }
        };
        match n.kind {
            NodeKind::Mesh | NodeKind::Convex => {
                if n.indices.len() < 3 {
                    continue;
                }
                for t in n.indices.chunks_exact(3) {
                    let p0 = n.to_object(n.positions[t[0] as usize]);
                    let p1 = n.to_object(n.positions[t[1] as usize]);
                    let p2 = n.to_object(n.positions[t[2] as usize]);
                    let cls = obstacle_class(p0, p1, p2);
                    tris.push((p0, p1, p2, cls));
                }
            }
            NodeKind::Box => {
                for (p0, p1, p2) in box_tris(n) {
                    let cls = obstacle_class(p0, p1, p2);
                    tris.push((p0, p1, p2, cls));
                }
            }
            NodeKind::Capsule => {
                if let Some(cap) = n.capsule {
                    let a = n.to_object(cap.a);
                    let b = n.to_object(cap.b);
                    let r = (cap.radius * scale).max(0.08);
                    let cls = if r >= 0.28 { OBS_TREE_THICK } else { OBS_TREE_THIN };
                    for (p0, p1, p2) in capsule_tris(a, b, r) {
                        tris.push((p0, p1, p2, cls));
                    }
                }
            }
            NodeKind::Points | NodeKind::Sphere => {}
        }
    }
    if tris.is_empty() {
        return None;
    }
    let bmin = c.bbox[0];
    let bmax = c.bbox[1];
    let max_r = [bmin[0].abs().max(bmax[0].abs()), bmin[2].abs().max(bmax[2].abs())]
        .iter()
        .copied()
        .fold(0.0f32, f32::max)
        * 1.42;
    Some(CachedCollision { max_radius: max_r.max(4.0), tris })
}

fn crop_heightmap(hm: &Heightmap, min_x: f32, min_z: f32, max_x: f32, max_z: f32) -> (u32, u32, [f32; 2], Vec<f32>) {
    let cs = hm.cell_size;
    let x0 = (((min_x - hm.origin[0]) / cs).floor() as i32).clamp(0, (hm.width as i32) - 2) as u32;
    let z0 = (((min_z - hm.origin[1]) / cs).floor() as i32).clamp(0, (hm.height as i32) - 2) as u32;
    let x1 = (((max_x - hm.origin[0]) / cs).ceil() as i32).clamp((x0 as i32) + 1, (hm.width as i32) - 1) as u32;
    let z1 = (((max_z - hm.origin[1]) / cs).ceil() as i32).clamp((z0 as i32) + 1, (hm.height as i32) - 1) as u32;
    let cw = x1 - x0 + 1;
    let ch = z1 - z0 + 1;
    let mut heights = Vec::with_capacity((cw * ch) as usize);
    for z in z0..=z1 {
        let row = (z as usize) * (hm.width as usize);
        for x in x0..=x1 {
            heights.push(hm.metres(hm.data[row + x as usize]));
        }
    }
    let origin = [hm.origin[0] + (x0 as f32) * cs, hm.origin[1] + (z0 as f32) * cs];
    (cw, ch, origin, heights)
}

fn main() -> Result<()> {
    let t0 = Instant::now();
    let Args { game: game_dir, pois: pois_path, out: out_path, report: report_path } = parse_args()?;
    let pois: LevelPois = serde_json::from_str(
        &fs::read_to_string(&pois_path).with_context(|| format!("reading {}", pois_path.display()))?,
    )?;

    let level_file = game_dir.join(&pois.level_path);
    let raw = fs::read(&level_file).with_context(|| format!("reading {}", level_file.display()))?;
    let level = Level::parse(&raw).with_context(|| format!("parsing {}", level_file.display()))?;

    let ever_sha1 = level.export_info()?.and_then(|e| e.sha1).unwrap_or([0u8; 20]);
    let aces_meta = read_aces_meta(&game_dir, &pois.level);
    let water_level = aces_meta.water_level;

    let phys_map = phys_map::PhysMap::read(&level, &pois.map.road_materials)
        .with_context(|| format!("extracting {} ground materials", pois.level))?;
    let roads = phys_map.as_ref().filter(|map| map.has_road());

    let hm = level.heightmap()?.with_context(|| format!("{} has no HM2 heightmap", pois.level))?;
    let (cw, ch, crop_origin, heights) = crop_heightmap(
        &hm,
        pois.bounds_min[0],
        pois.bounds_min[1],
        pois.bounds_max[0],
        pois.bounds_max[1],
    );
    let crop_max_x = crop_origin[0] + ((cw - 1) as f32) * hm.cell_size;
    let crop_max_z = crop_origin[1] + ((ch - 1) as f32) * hm.cell_size;
    println!(
        "{}: HM2 full={}x{} cs={:.2}m -> crop={}x{} [{:.0}..{:.0}]x[{:.0}..{:.0}] water={:.2}m",
        pois.level,
        hm.width,
        hm.height,
        hm.cell_size,
        cw,
        ch,
        crop_origin[0],
        crop_max_x,
        crop_origin[1],
        crop_max_z,
        water_level
    );

    // Collect distinct placed RendInst pools from RIGz
    let layers = level.rendinst_layers()?;
    let mut pool_names: HashSet<String> = HashSet::new();
    for layer in &layers {
        for (pool, cnt) in layer.pools.iter().zip(layer.counts()) {
            if cnt > 0 {
                pool_names.insert(pool.name.clone());
            }
        }
    }

    let res_index = ResourceIndex::build(&game_dir, &[COLLISION])?;

    // Group collision loads by .grp file so each pack is read once
    let mut by_pack: HashMap<PathBuf, Vec<(String, String)>> = HashMap::new();
    let mut no_collision = 0usize;
    for name in &pool_names {
        let res_name = format!("{name}_collision");
        if let Some(p) = res_index.find(COLLISION, &res_name) {
            by_pack.entry(p.to_path_buf()).or_default().push((name.clone(), res_name));
        } else {
            no_collision += 1;
        }
    }

    let excluded_cover: HashSet<_> = pois.cover.excluded_rendinst.iter().map(|name| name.to_ascii_lowercase()).collect();
    let platforms: HashSet<_> = pois.map.walkable_rendinst.iter().map(|name| name.to_ascii_lowercase()).collect();
    let mut cached_cols: HashMap<String, CachedCollision> = HashMap::new();
    let mut pool_reports: HashMap<String, PoolReport> = HashMap::new();
    for (pack_path, items) in &by_pack {
        let Ok(bytes) = fs::read(pack_path) else { continue };
        let Ok(pack) = GrpPack::parse(&bytes) else { continue };
        for (pool_name, res_name) in items {
            let Some(res) = pack.find(res_name, COLLISION) else { continue };
            let Ok(col) = Collision::parse(res_name, pack.data(res)) else { continue };
            let key = pool_name.to_ascii_lowercase();
            let damage = aces_meta.damage.get(&key);
            let meta = classify_pool(pool_name, damage, &pois.nav);
            let cover_allowed = !excluded_cover.contains(&key);
            let platform = platforms.contains(&key);
            let class = if meta.is_soft_foliage {
                "foliage"
            } else if platform {
                "platform"
            } else if meta.is_bridge {
                "bridge"
            } else if meta.is_crushable {
                "crushable"
            } else if cover_allowed {
                "hard"
            } else {
                "hardNoCover"
            };
            let [lo, hi] = col.bbox;
            pool_reports.insert(pool_name.clone(), PoolReport {
                name: pool_name.clone(),
                instances: 0,
                class,
                destruction_impulse: damage.and_then(|d| d.destruction_impulse),
                ri_extra_hp: damage.and_then(|d| d.ri_extra_hp),
                collision_size: Some([hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2]]),
            });
            if let Some(cc) = build_cached_collision(&col, &meta, cover_allowed, platform) {
                cached_cols.insert(pool_name.clone(), cc);
            }
        }
    }

    // Stream placed collision triangles inside the cropped battle area
    let pad = 16.0;
    let mut verts: Vec<[f32; 3]> = Vec::with_capacity(200_000);
    let mut tris: Vec<([u32; 3], u8)> = Vec::with_capacity(100_000);
    let mut inst_used = 0usize;
    let mut cls_counts = [0usize; 8];

    for layer in &layers {
        let instances = layer.instances()?;
        for inst in instances {
            let Some(pool) = layer.pools.get(inst.pool) else { continue };
            let pos = inst.tm[3];
            if report_path.is_some()
                && pos[0] >= crop_origin[0] && pos[0] <= crop_max_x
                && pos[2] >= crop_origin[1] && pos[2] <= crop_max_z
            {
                pool_reports
                    .entry(pool.name.clone())
                    .or_insert_with(|| {
                        let damage = aces_meta.damage.get(&pool.name.to_ascii_lowercase());
                        PoolReport {
                            name: pool.name.clone(),
                            instances: 0,
                            class: "noCollision",
                            destruction_impulse: damage.and_then(|d| d.destruction_impulse),
                            ri_extra_hp: damage.and_then(|d| d.ri_extra_hp),
                            collision_size: None,
                        }
                    })
                    .instances += 1;
            }
            let Some(cc) = cached_cols.get(&pool.name) else { continue };
            // Quick XZ culling using instance scale + object bounding radius
            let sx = (inst.tm[0][0].powi(2) + inst.tm[0][1].powi(2) + inst.tm[0][2].powi(2)).sqrt();
            let sz = (inst.tm[2][0].powi(2) + inst.tm[2][1].powi(2) + inst.tm[2][2].powi(2)).sqrt();
            let rad = cc.max_radius * sx.max(sz).max(1.0);
            if pos[0] + rad < crop_origin[0] - pad
                || pos[0] - rad > crop_max_x + pad
                || pos[2] + rad < crop_origin[1] - pad
                || pos[2] - rad > crop_max_z + pad
            {
                continue;
            }
            inst_used += 1;
            for &(p0, p1, p2, cls) in &cc.tris {
                let w0 = transform_point(&inst.tm, p0);
                let w1 = transform_point(&inst.tm, p1);
                let w2 = transform_point(&inst.tm, p2);
                let base = verts.len() as u32;
                verts.push(w0);
                verts.push(w1);
                verts.push(w2);
                tris.push(([base, base + 1, base + 2], cls));
                if (cls as usize) < cls_counts.len() {
                    cls_counts[cls as usize] += 1;
                }
            }
        }
    }

    println!(
        "  RIGz: pools={} cols={} noCol={} instancesInBounds={} obsTris={} [hard={} bridge={} crush={} treeThick={} treeThin={} collisionOnly={} platform={} platformCollisionOnly={}] ({:.2}s)",
        pool_names.len(),
        cached_cols.len(),
        no_collision,
        inst_used,
        tris.len(),
        cls_counts[0],
        cls_counts[1],
        cls_counts[2],
        cls_counts[3],
        cls_counts[4],
        cls_counts[5],
        cls_counts[6],
        cls_counts[7],
        t0.elapsed().as_secs_f32()
    );

    if let Some(parent) = out_path.parent() {
        fs::create_dir_all(parent)?;
    }
    let mut w = BufWriter::new(File::create(&out_path)?);
    // WtoGeoHeader (must match native/wto-nav/wto_nav_format.h byte-for-byte)
    w.write_all(WTO_GEO_MAGIC)?;
    w.write_all(&WTO_GEO_VERSION.to_le_bytes())?;
    let mut flags = 0;
    if roads.is_some() {
        flags |= WTO_GEO_FLAG_ROAD_MASK;
    }
    if !pois.map.downhill_links.is_empty() {
        flags |= WTO_GEO_FLAG_DOWNHILL_LINKS;
    }
    w.write_all(&flags.to_le_bytes())?;
    w.write_all(&ever_sha1)?;
    w.write_all(&water_level.to_le_bytes())?;
    w.write_all(&crop_origin[0].to_le_bytes())?;
    w.write_all(&crop_origin[1].to_le_bytes())?;
    w.write_all(&crop_max_x.to_le_bytes())?;
    w.write_all(&crop_max_z.to_le_bytes())?;
    w.write_all(&cw.to_le_bytes())?;
    w.write_all(&ch.to_le_bytes())?;
    w.write_all(&hm.cell_size.to_le_bytes())?;
    w.write_all(&crop_origin[0].to_le_bytes())?;
    w.write_all(&crop_origin[1].to_le_bytes())?;
    w.write_all(&(verts.len() as u32).to_le_bytes())?;
    w.write_all(&(tris.len() as u32).to_le_bytes())?;

    // Heightmap float32 samples
    for h in &heights {
        w.write_all(&h.to_le_bytes())?;
    }
    // Obstacle vertices (float32 x 3)
    for v in &verts {
        w.write_all(&v[0].to_le_bytes())?;
        w.write_all(&v[1].to_le_bytes())?;
        w.write_all(&v[2].to_le_bytes())?;
    }
    // Obstacle triangles (uint32 x 3 + uint8 class)
    for (idx, cls) in &tris {
        w.write_all(&idx[0].to_le_bytes())?;
        w.write_all(&idx[1].to_le_bytes())?;
        w.write_all(&idx[2].to_le_bytes())?;
        w.write_all(&[*cls])?;
    }
    if let Some(roads) = roads {
        roads.write_road_mask(&mut w)?;
    }
    if !pois.map.downhill_links.is_empty() {
        w.write_all(&(pois.map.downhill_links.len() as u32).to_le_bytes())?;
        for link in &pois.map.downhill_links {
            link.write(&mut w)?;
        }
    }
    w.flush()?;
    println!("  wrote {} ({:.1} MB)", out_path.display(), fs::metadata(&out_path)?.len() as f64 / (1024.0 * 1024.0));

    if let Some(report_path) = report_path {
        let stats = phys_map
            .as_ref()
            .map(|map| map.material_stats(crop_origin, [crop_max_x, crop_max_z]))
            .unwrap_or_default();
        let total = stats.iter().map(|s| s.texels).sum::<u64>().max(1) as f64;
        let mut ground_materials: Vec<_> = stats
            .into_iter()
            .map(|s| MaterialReport { name: s.name, road: s.road, share: s.texels as f64 / total })
            .collect();
        ground_materials.sort_by(|a, b| b.share.total_cmp(&a.share));
        let mut pools: Vec<_> = pool_reports.into_values().filter(|p| p.instances > 0).collect();
        pools.sort_by(|a, b| b.instances.cmp(&a.instances).then_with(|| a.name.cmp(&b.name)));
        let report = ExtractReport { level: pois.level.clone(), ground_materials, pools };
        fs::write(&report_path, serde_json::to_string_pretty(&report)?)?;
        println!("  wrote report {}", report_path.display());
    }
    Ok(())
}
