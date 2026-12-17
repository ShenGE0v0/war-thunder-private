use std::io::{Read, Write};

use anyhow::{bail, ensure, Context, Result};
use wt_unpack::bytes::Reader;
use wt_unpack::level::Level;

// Dagor's physMapLoad.cpp and treeBitmap.cpp define the LMp2 block and its bitmap.
const MIP_SIZE: usize = 16;
const MASK_TEXTURE_SIZE: usize = 32;
const MAX_PAYLOAD: usize = 256 * 1024 * 1024;
const MAX_GRID_CELLS: usize = 64 * 1024 * 1024;

/// The decoded ground material map: one LMp2 material index per texel, with decals painted on top.
pub struct PhysMap {
    size: usize,
    origin: [f32; 2],
    cell_size: f32,
    cells: Vec<u8>,
    materials: Vec<String>,
    is_road: Vec<bool>,
}

pub struct MaterialStat {
    pub name: String,
    pub road: bool,
    pub texels: u64,
}

impl PhysMap {
    pub fn read(level: &Level<'_>, road_materials: &[String]) -> Result<Option<Self>> {
        let Some(info) = level.phys_map_info()? else {
            return Ok(None);
        };
        if info.size == [0, 0] {
            return Ok(None);
        }
        let size = info.size[0] as usize;
        ensure!(
            info.size[0] == info.size[1] && size.is_power_of_two() && size * size <= MAX_GRID_CELLS,
            "unsupported LMp2 bitmap size {:?}",
            info.size
        );
        ensure!(
            info.metres_per_texel.is_finite() && info.metres_per_texel > 0.0
                && info.world_origin.iter().all(|p| p.is_finite()),
            "invalid LMp2 world transform"
        );

        let is_road: Vec<_> = info
            .materials
            .iter()
            .map(|name| {
                matches!(
                    name.to_ascii_lowercase().as_str(),
                    "road" | "roadsoil" | "roadsand" | "roadsnow" | "roadmud"
                ) || road_materials.iter().any(|material| name.eq_ignore_ascii_case(material))
            })
            .collect();

        let block = level.find("LMp2").context("missing LMp2 block")?;
        let mut reader = Reader::at(block.data, 8)?;
        for _ in &info.materials {
            let len = reader.u32()? as usize;
            reader.skip(len.next_multiple_of(4))?;
        }
        let legacy_size = if info.version == 0 {
            let width = reader.u32()? as usize;
            let height = reader.u32()? as usize;
            reader.skip(3 * 4)?;
            ensure!(width == height && width.is_power_of_two(), "invalid LMp2 level-1 bitmap size");
            Some(width)
        } else {
            None
        };
        reader.skip(5 * 4)?; // Dimensions, world origin and metres per texel.
        let block_header = reader.u32()?;
        let packed = reader.bytes((block_header & 0x3fff_ffff) as usize)?;
        let payload = unpack(block_header >> 30, packed)?;
        let mut reader = Reader::new(&payload);
        if let Some(size) = legacy_size {
            read_tree(&mut reader, None, [0, 0], size)?;
        }

        let mut mask = Self {
            size,
            origin: info.world_origin,
            cell_size: info.metres_per_texel,
            cells: vec![0; size * size],
            materials: info.materials.clone(),
            is_road,
        };
        read_tree(&mut reader, Some(&mut mask), [0, 0], size)?;
        let decals = read_decals(&mut reader, info.version)?;
        let textures = if info.version == 0 {
            &[][..]
        } else {
            let count = usize::from(reader.u16()?);
            reader.bytes(count * MASK_TEXTURE_SIZE * size_of::<u32>())?
        };
        for decal in &decals {
            for group in &decal.groups {
                let texture_bytes = MASK_TEXTURE_SIZE * size_of::<u32>();
                let start = usize::from(group.texture_id) * texture_bytes;
                let texture = textures.get(start..start + texture_bytes);
                for (index, face) in group.faces.chunks_exact(6).enumerate() {
                    let vertices = indexed_points(face, &decal.vertices)?;
                    let uvs = texture
                        .map(|_| indexed_points(&group.uv_faces[index * 6..index * 6 + 6], &decal.uvs))
                        .transpose()?;
                    mask.paint_triangle(vertices, group.material, texture.zip(uvs));
                }
            }
        }
        let roads = mask.cells.iter().filter(|&&cell| mask.cell_is_road(cell)).count();
        println!("  LMp2: {size}x{size} at {:.2} m, {roads} road texels", mask.cell_size);
        Ok(Some(mask))
    }

    pub fn has_road(&self) -> bool {
        self.cells.iter().any(|&cell| self.cell_is_road(cell))
    }

    /// Texel counts per material inside the given world XZ rectangle.
    pub fn material_stats(&self, min: [f32; 2], max: [f32; 2]) -> Vec<MaterialStat> {
        let to_cell = |v: f32, axis: usize| {
            (((v - self.origin[axis]) / self.cell_size).floor().max(0.0) as usize).min(self.size)
        };
        let mut counts = vec![0u64; 256];
        for z in to_cell(min[1], 1)..to_cell(max[1], 1) {
            for x in to_cell(min[0], 0)..to_cell(max[0], 0) {
                counts[usize::from(self.cells[z * self.size + x])] += 1;
            }
        }
        counts
            .iter()
            .enumerate()
            .filter(|&(_, &texels)| texels > 0)
            .map(|(index, &texels)| MaterialStat {
                name: self.materials.get(index).cloned().unwrap_or_else(|| format!("#{index}")),
                road: self.cell_is_road(index as u8),
                texels,
            })
            .collect()
    }

    /// Writes the `.wtogeo` road mask section: one byte per texel, 1 = road.
    pub fn write_road_mask(&self, out: &mut impl Write) -> std::io::Result<()> {
        out.write_all(&(self.size as u32).to_le_bytes())?;
        out.write_all(&self.origin[0].to_le_bytes())?;
        out.write_all(&self.origin[1].to_le_bytes())?;
        out.write_all(&self.cell_size.to_le_bytes())?;
        let road: Vec<u8> = self.cells.iter().map(|&cell| u8::from(self.cell_is_road(cell))).collect();
        out.write_all(&road)
    }

    fn cell_is_road(&self, material: u8) -> bool {
        self.is_road.get(usize::from(material)).copied().unwrap_or(false)
    }

    fn fill(&mut self, [x, z]: [usize; 2], size: usize, material: u8) {
        for row in z..z + size {
            let start = row * self.size + x;
            self.cells[start..start + size].fill(material);
        }
    }

    fn paint_triangle(
        &mut self,
        vertices: [[f32; 2]; 3],
        material: u8,
        mask: Option<(&[u8], [[f32; 2]; 3])>,
    ) {
        let [a, b, c] = vertices.map(|[x, z]| {
            [(x - self.origin[0]) / self.cell_size, (z - self.origin[1]) / self.cell_size]
        });
        let area = edge(a, b, c);
        if !area.is_finite() || area.abs() <= f32::EPSILON {
            return;
        }
        let x0 = a[0].min(b[0]).min(c[0]).floor() as usize;
        let x1 = (a[0].max(b[0]).max(c[0]).ceil() as usize).min(self.size);
        let z0 = a[1].min(b[1]).min(c[1]).floor() as usize;
        let z1 = (a[1].max(b[1]).max(c[1]).ceil() as usize).min(self.size);
        for z in z0..z1 {
            for x in x0..x1 {
                let p = [x as f32 + 0.5, z as f32 + 0.5];
                let weights = [edge(b, c, p) / area, edge(c, a, p) / area, edge(a, b, p) / area];
                if weights.iter().all(|weight| *weight >= 0.0)
                    && mask.is_none_or(|(tex, uv)| mask_covers(tex, uv, weights))
                {
                    self.cells[z * self.size + x] = material;
                }
            }
        }
    }
}

fn unpack(codec: u32, packed: &[u8]) -> Result<Vec<u8>> {
    match codec {
        1 => {
            let decoder = ruzstd::decoding::StreamingDecoder::new(packed).context("LMp2 zstd header")?;
            let mut bytes = Vec::new();
            decoder.take(MAX_PAYLOAD as u64 + 1).read_to_end(&mut bytes)?;
            ensure!(bytes.len() <= MAX_PAYLOAD, "LMp2 zstd payload is too large");
            Ok(bytes)
        }
        2 => {
            let mut reader = Reader::new(packed);
            let size = reader.u32()? as usize;
            ensure!(size <= MAX_PAYLOAD, "LMp2 Oodle payload is too large");
            let mut bytes = vec![0; size];
            lztans::decode(reader.rest(), &mut bytes)
                .map_err(|err| anyhow::anyhow!("LMp2 Oodle decode: {err:?}"))?;
            Ok(bytes)
        }
        _ => bail!("unsupported LMp2 block codec {codec}"),
    }
}

fn read_tree(
    reader: &mut Reader<'_>,
    mut mask: Option<&mut PhysMap>,
    origin: [usize; 2],
    size: usize,
) -> Result<()> {
    let flags = reader.u8()?;
    if reader.u8()? == 0 {
        if let Some(mask) = mask {
            mask.fill(origin, size, flags);
        }
        return Ok(());
    }
    if flags & 0x80 != 0 {
        let shift = u32::from(flags & 0x7f) + 1;
        ensure!(shift <= size.ilog2(), "invalid LMp2 bitmap subdivision");
        let stride = 1 << shift;
        let child_size = size / stride;
        for z in 0..stride {
            for x in 0..stride {
                let child = [origin[0] + x * child_size, origin[1] + z * child_size];
                read_tree(reader, mask.as_deref_mut(), child, child_size)?;
            }
        }
        return Ok(());
    }

    let mip = (flags & 0x70) >> 4;
    ensure!((1..=4).contains(&mip), "invalid LMp2 bitmap mip");
    let texel = 1 << (mip - 1);
    ensure!(size == MIP_SIZE * texel || mask.is_none(), "LMp2 bitmap leaf size mismatch");
    let bits = match flags & 0x0c {
        0x04 => 1,
        0x08 => 2,
        0 => 8,
        _ => bail!("invalid LMp2 bitmap palette"),
    };
    let palette_len = if bits < 8 { 1 << bits } else { 0 };
    let palette = reader.bytes(palette_len)?;
    let data = reader.bytes(MIP_SIZE * MIP_SIZE * bits / 8)?;
    if let Some(mask) = mask {
        for z in 0..MIP_SIZE {
            for x in 0..MIP_SIZE {
                let bit = (z * MIP_SIZE + x) * bits;
                let value = (usize::from(data[bit / 8]) >> (bit % 8)) & ((1 << bits) - 1);
                let material = if palette.is_empty() { value as u8 } else { palette[value] };
                mask.fill([origin[0] + x * texel, origin[1] + z * texel], texel, material);
            }
        }
    }
    Ok(())
}

struct Decal<'a> {
    vertices: Vec<[f32; 2]>,
    uvs: Vec<[f32; 2]>,
    groups: Vec<DecalFaces<'a>>,
}

struct DecalFaces<'a> {
    material: u8,
    faces: &'a [u8],
    texture_id: u16,
    uv_faces: &'a [u8],
}

fn read_points(reader: &mut Reader<'_>) -> Result<Vec<[f32; 2]>> {
    let count = usize::from(reader.u16()?);
    (0..count)
        .map(|_| {
            let point = [reader.f32()?, reader.f32()?];
            ensure!(point.iter().all(|v| v.is_finite()), "non-finite LMp2 decal vertex");
            Ok(point)
        })
        .collect()
}

fn read_decals<'a>(reader: &mut Reader<'a>, version: u32) -> Result<Vec<Decal<'a>>> {
    let count = reader.u16()?;
    let mut decals = Vec::new();
    for _ in 0..count {
        let vertices = read_points(reader)?;
        let uvs = if version > 0 { read_points(reader)? } else { Vec::new() };
        let mut groups = Vec::new();
        loop {
            let material = reader.u8()?;
            let face_bytes = usize::from(reader.u16()?) * 6;
            if face_bytes == 0 {
                break;
            }
            let faces = reader.bytes(face_bytes)?;
            let (texture_id, uv_faces) = if version > 0 {
                (reader.u16()?, reader.bytes(face_bytes)?)
            } else {
                (u16::MAX, &[][..])
            };
            groups.push(DecalFaces {
                material,
                faces,
                texture_id,
                uv_faces,
            });
        }
        decals.push(Decal { vertices, uvs, groups });
    }
    Ok(decals)
}

fn indexed_points(indices: &[u8], points: &[[f32; 2]]) -> Result<[[f32; 2]; 3]> {
    let mut reader = Reader::new(indices);
    let mut triangle = [[0.0; 2]; 3];
    for point in &mut triangle {
        *point = *points.get(usize::from(reader.u16()?)).context("LMp2 decal index outside its vertex list")?;
    }
    Ok(triangle)
}

fn edge(a: [f32; 2], b: [f32; 2], p: [f32; 2]) -> f32 {
    (b[0] - a[0]) * (p[1] - a[1]) - (b[1] - a[1]) * (p[0] - a[0])
}

fn mask_covers(texture: &[u8], uv: [[f32; 2]; 3], weights: [f32; 3]) -> bool {
    let texel = |axis: usize| {
        let value = uv[0][axis] * weights[0] + uv[1][axis] * weights[1] + uv[2][axis] * weights[2];
        ((value - value.floor()) * (MASK_TEXTURE_SIZE - 1) as f32) as usize
    };
    let x = texel(0);
    let z = texel(1);
    texture[z * size_of::<u32>() + x / 8] & (1 << (x % 8)) != 0
}
