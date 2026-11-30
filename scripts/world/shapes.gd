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
    # 구를 8조각(팔분원)으로 나눠 각 조각을 자기 모서리 쪽으로 밀어냄. 조각 경계(적도·경도 90°마다)는 점을 두 벌 두어
    # 그 사이 띠가 평평한 면이 되게 한다 (면 위 법선이 기울지 않아 툰 명암이 고르게 나옴)
    var q := 3                     # 90°당 분할 (모서리가 작아서 이 정도로 매끈)
    var rows: Array = []           # [위도각, y 쪽(+1/-1)]
    for i in q + 1:
        rows.append([PI * 0.5 * float(i) / q, 1.0])
    for i in q + 1:
        rows.append([PI * 0.5 + PI * 0.5 * float(i) / q, -1.0])
    var cols: Array = []           # [경도각, x 쪽, z 쪽]
    for k in 4:
        var mid := TAU * (float(k) + 0.5) / 4.0
        for j2 in q + 1:
            cols.append([TAU * (float(k) + float(j2) / q) / 4.0, signf(cos(mid)), signf(sin(mid))])
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    var nc := cols.size()
    var pts: Array[Vector3] = []
    var nrm: Array[Vector3] = []
    for rw in rows:
        var th: float = rw[0]
        for cl in cols:
            var ph: float = cl[0]
            var n := Vector3(sin(th) * cos(ph), cos(th), sin(th) * sin(ph))
            nrm.append(n)
            pts.append(n * r + Vector3(float(cl[1]) * half.x, float(rw[1]) * half.y, float(cl[2]) * half.z))
    var quad := func(a: int, b: int, c: int, d: int) -> void:
        for k in [a, b, c, a, c, d]:
            st.set_normal(nrm[k])
            st.add_vertex(pts[k])
    for i in rows.size() - 1:
        for j2 in nc:
            var j3 := (j2 + 1) % nc
            quad.call(i * nc + j2, (i + 1) * nc + j2, (i + 1) * nc + j3, i * nc + j3)
    # 윗면·아랫면 가운데 사각형 (극의 네 점)
    for side: float in [1.0, -1.0]:
        var y: float = half.y * side + r * side
        var nn := Vector3(0.0, side, 0.0)
        var c4 := [Vector3(half.x, y, half.z), Vector3(-half.x, y, half.z), Vector3(-half.x, y, -half.z), Vector3(half.x, y, -half.z)]
        var order := [0, 2, 1, 0, 3, 2] if side < 0.0 else [0, 1, 2, 0, 2, 3]
        for k in order:
            st.set_normal(nn)
            st.add_vertex(c4[k])
    st.index()                     # 같은 정점 합치기 (정점 수 감소)
    var mesh := st.commit()
    _cache[key] = mesh
    return mesh
