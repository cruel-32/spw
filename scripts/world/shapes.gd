extends RefCounted
## 모서리가 둥근 상자 메시 — 기본 BoxMesh 의 각진 "기본 도형" 느낌을 없앰 (충돌은 그대로 상자)
## 만드는 법: 반지름 r 인 구의 점들을 축마다 (반 크기 - r) 만큼 바깥으로 밀어냄 → 평평한 면 + 둥근 모서리
## 같은 크기는 한 번만 만들어 같이 씀

static var _cache := {}


static func rounded_box(size: Vector3, radius: float = -1.0) -> Mesh:
    var r := radius
    if r < 0.0:
        r = clampf(minf(size.x, minf(size.y, size.z)) * 0.18, 0.02, 0.35)
    r = minf(r, minf(size.x, minf(size.y, size.z)) * 0.5 - 0.001)
    if r <= 0.004:
        var bm := BoxMesh.new()
        bm.size = size
        return bm
    var key := "%.3f_%.3f_%.3f_%.3f" % [size.x, size.y, size.z, r]
    if _cache.has(key):
        return _cache[key]
    var half := size * 0.5 - Vector3(r, r, r)
    var rings := 12
    var segs := 24
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    var verts: Array[Vector3] = []
    var norms: Array[Vector3] = []
    # 위도는 극을 피해 반 칸씩 밀고(가운데 줄이 생기지 않게), 경도도 반 칸 밀어 축 위 점이 없게
    for i in rings + 1:
        var th := PI * float(i) / rings
        for j in segs + 1:
            var ph := TAU * (float(j) + 0.5) / segs
            var n := Vector3(sin(th) * cos(ph), cos(th), sin(th) * sin(ph))
            var off := Vector3(signf(n.x) if absf(n.x) > 1e-5 else 0.0, signf(n.y) if absf(n.y) > 1e-5 else 0.0, signf(n.z) if absf(n.z) > 1e-5 else 0.0)
            verts.append(n * r + off * half)
            norms.append(n)
    # 위도 가운데(적도)에서 위아래 반구를 잇는 띠가 옆면이 되도록, 적도 줄을 두 벌로 (위쪽 밀기·아래쪽 밀기)
    var idx := func(i: int, j: int) -> int: return i * (segs + 1) + j
    for i in rings:
        for j in segs:
            var a: int = idx.call(i, j)
            var b: int = idx.call(i + 1, j)
            var c: int = idx.call(i + 1, j + 1)
            var d: int = idx.call(i, j + 1)
            for k in [a, b, c, a, c, d]:
                st.set_normal(norms[k])
                st.set_uv(Vector2(float(k % (segs + 1)) / segs, float(k / (segs + 1)) / rings))
                st.add_vertex(verts[k])
    var mesh := st.commit()
    _cache[key] = mesh
    return mesh
