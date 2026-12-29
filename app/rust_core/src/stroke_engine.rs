//! Compute-heavy geometry & stroke-indexing kernels for the infinite scratchpad.
//!
//! All functions operate on flat `f64` arrays so Dart FFI can call them with
//! zero serialization overhead and deterministic C ABI layout.

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct BBox {
    pub min_x: f64,
    pub min_y: f64,
    pub max_x: f64,
    pub max_y: f64,
}

impl BBox {
    #[inline]
    pub fn intersects(&self, other: &BBox) -> bool {
        self.min_x <= other.max_x
            && self.max_x >= other.min_x
            && self.min_y <= other.max_y
            && self.max_y >= other.min_y
    }
}

/// Compute axis-aligned bounding boxes (min_x, min_y, max_x, max_y) padded by stroke width.
/// Input `boxes`: flattened `[min_x, min_y, max_x, max_y, ...]` of length `count * 4`.
/// Returns number of visible stroke indices written to `out_indices`.
pub fn cull_visible_boxes(
    boxes: &[f64],
    count: usize,
    viewport: BBox,
    out_indices: &mut [i32],
) -> usize {
    let mut written = 0usize;
    let limit = out_indices.len();
    for i in 0..count {
        let base = i * 4;
        if base + 3 >= boxes.len() {
            break;
        }
        let b = BBox {
            min_x: boxes[base],
            min_y: boxes[base + 1],
            max_x: boxes[base + 2],
            max_y: boxes[base + 3],
        };
        if b.intersects(&viewport) {
            if written >= limit {
                break;
            }
            out_indices[written] = i as i32;
            written += 1;
        }
    }
    written
}

/// Shortest squared distance from point `(px, py)` to line segment `(ax, ay)-(bx, by)`.
#[inline]
pub fn point_segment_dist_sq(px: f64, py: f64, ax: f64, ay: f64, bx: f64, by: f64) -> f64 {
    let abx = bx - ax;
    let aby = by - ay;
    let len_sq = abx * abx + aby * aby;
    if len_sq <= 1e-12 {
        let dx = px - ax;
        let dy = py - ay;
        return dx * dx + dy * dy;
    }
    let t = (((px - ax) * abx + (py - ay) * aby) / len_sq).clamp(0.0, 1.0);
    let cx = ax + t * abx;
    let cy = ay + t * aby;
    let dx = px - cx;
    let dy = py - cy;
    dx * dx + dy * dy
}

/// Return `true` if point `(px, py)` is within `threshold` of a polyline given as flat `[x, y, ...]`.
pub fn hit_test_polyline(points_xy: &[f64], px: f64, py: f64, threshold: f64) -> bool {
    let n = points_xy.len() / 2;
    if n == 0 {
        return false;
    }
    let thresh_sq = threshold * threshold;
    if n == 1 {
        let dx = px - points_xy[0];
        let dy = py - points_xy[1];
        return dx * dx + dy * dy <= thresh_sq;
    }
    for i in 0..(n - 1) {
        let ax = points_xy[i * 2];
        let ay = points_xy[i * 2 + 1];
        let bx = points_xy[(i + 1) * 2];
        let by = points_xy[(i + 1) * 2 + 1];
        if point_segment_dist_sq(px, py, ax, ay, bx, by) <= thresh_sq {
            return true;
        }
    }
    false
}

/// Iterative Ramer-Douglas-Peucker simplification for `[x, y, p]` triples.
/// Preserves start/end points and pressure values, returning indices of kept points.
pub fn rdp_simplify_indices(points_xyp: &[f64], count: usize, epsilon: f64) -> Vec<usize> {
    if count <= 2 || epsilon <= 0.0 {
        return (0..count).collect();
    }
    let eps_sq = epsilon * epsilon;
    let mut keep = vec![false; count];
    keep[0] = true;
    keep[count - 1] = true;

    let mut stack = vec![(0usize, count - 1)];
    while let Some((start, end)) = stack.pop() {
        if end <= start + 1 {
            continue;
        }
        let ax = points_xyp[start * 3];
        let ay = points_xyp[start * 3 + 1];
        let bx = points_xyp[end * 3];
        let by = points_xyp[end * 3 + 1];

        let mut max_d_sq = -1.0f64;
        let mut split_idx = start;
        for i in (start + 1)..end {
            let px = points_xyp[i * 3];
            let py = points_xyp[i * 3 + 1];
            let d_sq = point_segment_dist_sq(px, py, ax, ay, bx, by);
            if d_sq > max_d_sq {
                max_d_sq = d_sq;
                split_idx = i;
            }
        }

        if max_d_sq > eps_sq {
            keep[split_idx] = true;
            stack.push((start, split_idx));
            stack.push((split_idx, end));
        }
    }

    keep.into_iter()
        .enumerate()
        .filter_map(|(i, k)| if k { Some(i) } else { None })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn culling_filters_correctly() {
        let boxes = [
            0.0, 0.0, 10.0, 10.0,      // inside
            100.0, 100.0, 120.0, 120.0, // outside
            -5.0, -5.0, 2.0, 2.0,      // intersecting edge
            50.0, -10.0, 60.0, -1.0,   // outside
        ];
        let vp = BBox {
            min_x: 0.0,
            min_y: 0.0,
            max_x: 50.0,
            max_y: 50.0,
        };
        let mut out = [0i32; 4];
        let n = cull_visible_boxes(&boxes, 4, vp, &mut out);
        assert_eq!(n, 2);
        assert_eq!(&out[..n], &[0, 2]);
    }

    #[test]
    fn hit_test_detects_segment() {
        let pts = [0.0, 0.0, 100.0, 0.0, 100.0, 100.0];
        assert!(hit_test_polyline(&pts, 50.0, 3.0, 5.0));
        assert!(!hit_test_polyline(&pts, 50.0, 20.0, 5.0));
        assert!(hit_test_polyline(&pts, 100.0, 50.0, 2.0));
    }

    #[test]
    fn rdp_removes_collinear_points() {
        let pts = [
            0.0, 0.0, 0.5,
            2.0, 0.1, 0.5,
            4.0, 0.0, 0.6,
            6.0, 0.05, 0.6,
            10.0, 0.0, 0.5,
        ];
        let kept = rdp_simplify_indices(&pts, 5, 0.5);
        assert_eq!(kept, vec![0, 4]);
    }

    #[test]
    fn rdp_preserves_sharp_corner() {
        let pts = [
            0.0, 0.0, 0.5,
            5.0, 0.0, 0.5,
            5.0, 5.0, 0.8,
            5.0, 10.0, 0.5,
        ];
        let kept = rdp_simplify_indices(&pts, 4, 0.5);
        assert_eq!(kept, vec![0, 1, 3]);
    }
}
