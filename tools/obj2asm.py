#!/usr/bin/env python3
import sys, os, math

def generate_torus(major_r=1.0, minor_r=0.42, major_seg=14, minor_seg=10):
    verts, faces = [], []
    for i in range(major_seg):
        theta = (i / major_seg) * 2.0 * math.pi
        cos_t, sin_t = math.cos(theta), math.sin(theta)
        for j in range(minor_seg):
            phi = (j / minor_seg) * 2.0 * math.pi
            cos_p, sin_p = math.cos(phi), math.sin(phi)
            r = major_r + minor_r * cos_p
            verts.append((r * cos_t, minor_r * sin_p, r * sin_t))

    for i in range(major_seg):
        ni = (i + 1) % major_seg
        for j in range(minor_seg):
            nj = (j + 1) % minor_seg
            v0, v1 = i * minor_seg + j, ni * minor_seg + j
            v2, v3 = ni * minor_seg + nj, i * minor_seg + nj
            faces.append((v0, v2, v1))
            faces.append((v0, v3, v2))
    return verts, faces

def load_obj(filename):
    verts, faces = [], []
    with open(filename, 'r') as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith('#'):
                continue
            parts = line.split()
            if parts[0] == 'v' and len(parts) >= 4:
                verts.append((float(parts[1]), float(parts[2]), float(parts[3])))
            elif parts[0] == 'f' and len(parts) >= 4:
                idxs = []
                for p in parts[1:]:
                    v_idx = int(p.split('/')[0])
                    idxs.append(len(verts) + v_idx if v_idx < 0 else v_idx - 1)
                for k in range(1, len(idxs) - 1):
                    faces.append((idxs[0], idxs[k], idxs[k + 1]))
    return verts, faces

def export_asm(verts, faces, out_path, prefix="model", scale_target=1200.0):
    xs, ys, zs = [v[0] for v in verts], [v[1] for v in verts], [v[2] for v in verts]
    cx, cy, cz = (min(xs)+max(xs))*0.5, (min(ys)+max(ys))*0.5, (min(zs)+max(zs))*0.5
    max_ext = max(max(xs)-min(xs), max(ys)-min(ys), max(zs)-min(zs)) or 1.0
    scale = (scale_target * 2.0) / max_ext

    norm_verts = [(int(round((x-cx)*scale)), int(round((y-cy)*scale)), int(round((z-cz)*scale))) for x,y,z in verts]

    valid_faces, normals = [], []
    for i0, i1, i2 in faces:
        v0, v1, v2 = norm_verts[i0], norm_verts[i1], norm_verts[i2]
        e1 = (v1[0]-v0[0], v1[1]-v0[1], v1[2]-v0[2])
        e2 = (v2[0]-v0[0], v2[1]-v0[1], v2[2]-v0[2])
        nx = e2[1]*e1[2] - e2[2]*e1[1]
        ny = e2[2]*e1[0] - e2[0]*e1[2]
        nz = e2[0]*e1[1] - e2[1]*e1[0]
        length = math.sqrt(nx*nx + ny*ny + nz*nz)
        if length < 1e-5:
            continue
        valid_faces.append((i0, i1, i2))
        normals.append((int(round(nx/length*1024)), int(round(ny/length*1024)), int(round(nz/length*1024))))

    P = prefix.upper()
    with open(out_path, 'w') as out:
        out.write(f"%define {P}_VERT_COUNT {len(norm_verts)}\n")
        out.write(f"%define {P}_FACE_COUNT {len(valid_faces)}\n\n")
        out.write(f"align 16\n{prefix}_verts:\n")
        for x, y, z in norm_verts:
            out.write(f"    dd {x:6d}, {y:6d}, {z:6d}\n")
        out.write(f"\nalign 16\n{prefix}_indices:\n")
        for i0, i1, i2 in valid_faces:
            out.write(f"    dd {i0:5d}, {i1:5d}, {i2:5d}\n")
        out.write(f"\nalign 16\n{prefix}_normals:\n")
        for nx, ny, nz in normals:
            out.write(f"    dd {nx:6d}, {ny:6d}, {nz:6d}\n")
        out.write(f"\n{prefix}_proj: times {len(norm_verts) * 3} dd 0\n")

    print(f"[{prefix}] -> {out_path}: {len(norm_verts)} вершин, {len(valid_faces)} треугольников")

if __name__ == "__main__":
    # 1. Центральный объект: Suzanne (если скачалась) или крупный тор
    if os.path.exists("/home/suleyman/my_baremetal/suzanne.obj") and "v " in open("/home/suleyman/my_baremetal/suzanne.obj", errors="ignore").read():
        v, f = load_obj("/home/suleyman/my_baremetal/suzanne.obj")
    else:
        print("suzanne.obj не найден, генерируем центральный тор...")
        v, f = generate_torus(1.0, 0.45, 18, 12)
    export_asm(v, f, "/home/suleyman/my_baremetal/mesh_center.inc", prefix="center", scale_target=1150.0)

    # 2. Спутник на орбите: компактный тор (140 вершин, 280 треугольников)
    sv, sf = generate_torus(1.0, 0.42, 14, 10)
    export_asm(sv, sf, "/home/suleyman/my_baremetal/mesh_sat.inc", prefix="sat", scale_target=380.0)
