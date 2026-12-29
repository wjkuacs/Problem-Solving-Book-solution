//! C ABI exports consumed by Flutter via `dart:ffi`.

pub mod stroke_engine;

use std::slice;
use stroke_engine::{cull_visible_boxes, hit_test_polyline, rdp_simplify_indices, BBox};

/// Returns the core engine ABI version (simple runtime health check).
#[no_mangle]
pub extern "C" fn rust_core_version() -> i32 {
    1
}

/// Filter strokes whose bounding box intersects `[vp_min_x, vp_min_y, vp_max_x, vp_max_y]`.
///
/// Safety: caller must pass valid pointers with at least `stroke_count * 4` f64 elements in
/// `boxes_ptr` and at least `out_capacity` i32 elements in `out_indices_ptr`.
#[no_mangle]
pub unsafe extern "C" fn rust_cull_strokes(
    boxes_ptr: *const f64,
    stroke_count: i32,
    vp_min_x: f64,
    vp_min_y: f64,
    vp_max_x: f64,
    vp_max_y: f64,
    out_indices_ptr: *mut i32,
    out_capacity: i32,
) -> i32 {
    if boxes_ptr.is_null() || out_indices_ptr.is_null() || stroke_count <= 0 || out_capacity <= 0 {
        return 0;
    }
    let count = stroke_count as usize;
    let boxes = slice::from_raw_parts(boxes_ptr, count * 4);
    let out = slice::from_raw_parts_mut(out_indices_ptr, out_capacity as usize);
    let vp = BBox {
        min_x: vp_min_x,
        min_y: vp_min_y,
        max_x: vp_max_x,
        max_y: vp_max_y,
    };
    cull_visible_boxes(boxes, count, vp, out) as i32
}

/// Check if point `(px, py)` hits a stroke polyline within `threshold`.
///
/// Safety: `points_xy_ptr` must contain at least `point_count * 2` f64 elements.
#[no_mangle]
pub unsafe extern "C" fn rust_hit_test_stroke(
    points_xy_ptr: *const f64,
    point_count: i32,
    px: f64,
    py: f64,
    threshold: f64,
) -> i32 {
    if points_xy_ptr.is_null() || point_count <= 0 {
        return 0;
    }
    let pts = slice::from_raw_parts(points_xy_ptr, (point_count as usize) * 2);
    if hit_test_polyline(pts, px, py, threshold) {
        1
    } else {
        0
    }
}

/// Simplify a stroke of `[x, y, pressure]` triples via Ramer-Douglas-Peucker.
/// Writes kept point indices into `out_indices_ptr` and returns the count.
///
/// Safety: `points_xyp_ptr` must have `point_count * 3` f64s and `out_indices_ptr` must have `out_capacity` i32s.
#[no_mangle]
pub unsafe extern "C" fn rust_simplify_stroke(
    points_xyp_ptr: *const f64,
    point_count: i32,
    epsilon: f64,
    out_indices_ptr: *mut i32,
    out_capacity: i32,
) -> i32 {
    if points_xyp_ptr.is_null() || out_indices_ptr.is_null() || point_count <= 0 || out_capacity <= 0 {
        return 0;
    }
    let count = point_count as usize;
    let pts = slice::from_raw_parts(points_xyp_ptr, count * 3);
    let kept = rdp_simplify_indices(pts, count, epsilon);
    let out = slice::from_raw_parts_mut(out_indices_ptr, out_capacity as usize);
    let n = kept.len().min(out.len());
    for i in 0..n {
        out[i] = kept[i] as i32;
    }
    n as i32
}
