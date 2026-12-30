part of 'nightscape_world.dart';

class _Arrival {
  _Arrival(this.start);
  final double start;
  final embers = _seeds(106, 703);
  final smoke = _seeds(92, 17);
  _Basalt? rock;
  late double age, strength, radius;
  late Offset head, tail;

  bool update(_Scene scene) {
    age = (scene.time - start) / 3.65;
    if (age < 0 || age >= 1) return false;
    strength = (.38 + .62 * _smooth(age * 2.1)) * _smooth((1 - age) * 4.3);
    final progress = .68 * age + .32 * age * age;
    final travel = Offset(scene.width * -.544, scene.height * .422);
    head = Offset(scene.width * .912, scene.height * .054) + travel * progress;
    tail = -travel / travel.distance;
    radius =
        scene.unit *
        (.016 + .039 * math.sin(progress * math.pi)) *
        (1 - .36 * _smooth((age - .65) * 3));
    return true;
  }

  void draw(Canvas canvas, _Scene scene) {
    final sprites = scene.sprites;
    final side = Offset(-tail.dy, tail.dx);
    final seconds = age * 3.65;
    final fade = _smooth((1 - age) * 4.3);
    final trail = radius * (11 + 4 * age);
    final velocity = tail.direction;
    sprites.add(head.dx, head.dy, radius * 10, _tint(0xff3316, strength * .46));
    final light = head + tail * (radius * 2.1);
    sprites.add(
      light.dx,
      light.dy,
      radius * 5.9,
      _tint(0xfb1f0a, strength * .55),
    );
    final count = scene.detail.fire;
    for (var index = count - 1; index >= 0; index--) {
      final puff = smoke[index];
      final fraction = (puff.across + seconds * .45) % 1;
      final whirl = puff.phase + seconds * 2.3;
      final width = .66 + fraction * 1.69;
      final offset =
          (puff.down - .5) * width +
          .42 * math.sin(whirl) +
          .25 * math.cos(fraction * 16 + seconds);
      final center =
          head + tail * (trail * fraction) + side * (radius * offset);
      final alpha = (1 - fraction) * strength;
      final extent = radius * width * (.72 + .76 * puff.depth);
      sprites.add(
        center.dx,
        center.dy,
        extent,
        _tint(index.isEven ? 0x442133 : 0x241d2e, alpha * .83),
        tile: 2,
        angle: whirl,
      );
      sprites.add(
        center.dx,
        center.dy,
        extent * .81,
        _tint(0xfa4121, alpha * alpha * .39),
        tile: 2,
        angle: whirl,
      );
    }
    for (var index = 0; index < count; index++) {
      final flame = smoke[index];
      final progress = (flame.down + seconds * (1.28 + .47 * flame.speed)) % 1;
      final fraction = 1 - progress;
      final whirl = flame.phase + progress * 7 + seconds * 5;
      final offset =
          ((flame.across - .5) * 2.24 + .36 * math.sin(whirl)) *
          (.82 + progress * .5);
      final center =
          head +
          tail * (radius * (progress * 7.9 - .6)) +
          side * (radius * offset);
      final alpha = fraction * fraction * (.56 + strength * .43) * fade;
      final extent =
          radius * (.67 + flame.depth * .99) * (.54 + fraction * .68);
      sprites.add(
        center.dx,
        center.dy,
        extent * 1.56,
        _tint(0xff2600, alpha),
        tile: 2,
        angle: whirl,
      );
      sprites.add(
        center.dx,
        center.dy,
        extent * .91,
        _tint(0xff6206, alpha * .87),
        tile: 2,
        angle: whirl,
      );
      sprites.add(
        center.dx,
        center.dy,
        extent * .51,
        _tint(0xffef93, alpha * .96),
        tile: 2,
        angle: -whirl,
      );
    }
    for (var index = 0; index < scene.detail.fragments; index++) {
      final ember = embers[index];
      final progress = (seconds * (.67 + ember.depth) + ember.across) % 1;
      final alpha = (1 - progress) * fade;
      final spread = (ember.down - .5) * (2.27 + 8 * progress);
      final center =
          head +
          tail * (radius * (progress * 13 - .86)) +
          side * (spread * radius);
      final size = radius * (.11 + ember.depth * .21) * alpha;
      sprites.add(
        center.dx,
        center.dy,
        size * 2.2,
        _tint(0xff4107, alpha * .78),
      );
      sprites.add(
        center.dx,
        center.dy,
        size * 1.7,
        _tint(0xffdc71, alpha),
        tile: 3,
        angle: velocity + spread * .061,
      );
      if (index % 7 == 0) {
        sprites.add(
          center.dx,
          center.dy,
          size * 1.64,
          _tint(0xff802b, alpha),
          tile: 1,
        );
        sprites.add(
          center.dx,
          center.dy,
          size,
          _tint(0x391420, alpha),
          tile: 2,
        );
      }
    }
    sprites.add(head.dx, head.dy, radius * 2.9, _tint(0xff3700, fade));
    sprites.add(head.dx, head.dy, radius * 2.2, _tint(0xffb830, fade));
    sprites.flush(canvas);
    canvas.save();
    canvas.translate(head.dx, head.dy);
    canvas.rotate(velocity);
    canvas.scale(radius);
    if (fade < 1) {
      canvas.saveLayer(
        const Rect.fromLTRB(-1.6, -1.7, 4.5, 1.7),
        Paint()..color = Color(_tint(0xffffff, fade)),
      );
    }
    final brush = scene.paint;
    for (final sign in const [-1, 1]) {
      final arc = Path()
        ..moveTo(-1.07, 0)
        ..cubicTo(-1.03, -1.02 * sign, .09, -1.47 * sign, 1.84, -1.15 * sign)
        ..quadraticBezierTo(
          3.07,
          -.81 * sign,
          4.3,
          (-1.02 + .24 * math.sin(seconds * 7)) * sign,
        )
        ..quadraticBezierTo(1.12, -.38 * sign, -.73, 0)
        ..close();
      brush.shader = ui.Gradient.linear(
        const Offset(-1, 0),
        const Offset(3.6, 0),
        const [
          Color(0xfffff3b7),
          Color(0xeaffab21),
          Color(0x8aff4301),
          Color(0x00ff1d00),
        ],
        const [0, .32, .65, 1],
      );
      canvas.drawPath(arc, brush..color = const Color(0xffffffff));
      brush.shader = null;
    }
    if (rock?.resolution != scene.detail.subdivisions) {
      rock = _Basalt(scene.detail.subdivisions);
    }
    rock!.draw(canvas, scene, seconds);
    if (fade < 1) canvas.restore();
    canvas.restore();
  }
}

class _Vector {
  const _Vector(this.east, this.up, this.near);
  final double east, up, near;

  _Vector operator +(_Vector other) =>
      _Vector(east + other.east, up + other.up, near + other.near);
  _Vector operator -(_Vector other) =>
      _Vector(east - other.east, up - other.up, near - other.near);
  _Vector operator *(double scale) =>
      _Vector(east * scale, up * scale, near * scale);
  double dot(_Vector other) =>
      east * other.east + up * other.up + near * other.near;
  _Vector cross(_Vector other) => _Vector(
    up * other.near - near * other.up,
    near * other.east - east * other.near,
    east * other.up - up * other.east,
  );
  _Vector get normalized => this * (1 / math.sqrt(dot(this)));
}

class _Plate {
  _Plate(this.first, this.second, this.third, this.normal, this.material);
  final int first, second, third, material;
  final _Vector normal;
  int seams = 0;
  double depth = 0;
  int color = 0;
}

class _Basalt {
  _Basalt(this.resolution) {
    vertices.addAll(const [
      _Vector(1, 0, 0),
      _Vector(0, 0, -1),
      _Vector(-1, 0, 0),
      _Vector(0, 0, 1),
      _Vector(0, 1, 0),
      _Vector(0, -1, 0),
    ]);
    final random = math.Random(223);
    final centers = List.generate(
      14,
      (_) => _Vector(
        random.nextDouble() - .5,
        random.nextDouble() - .5,
        random.nextDouble() - .5,
      ).normalized,
    );
    final midpoint = <int, int>{};
    final neighbors = <int, _Plate>{};
    int edge(int first, int second) =>
        math.min(first, second) * 1024 + math.max(first, second);
    int split(int first, int second) =>
        midpoint.putIfAbsent(edge(first, second), () {
          vertices.add((vertices[first] + vertices[second]).normalized);
          return vertices.length - 1;
        });
    void triangle(int first, int second, int third, int level) {
      if (level > 0) {
        final left = split(first, second),
            right = split(second, third),
            bottom = split(third, first);
        triangle(first, left, bottom, level - 1);
        triangle(left, second, right, level - 1);
        triangle(bottom, right, third, level - 1);
        triangle(left, right, bottom, level - 1);
        return;
      }
      final center = vertices[first] + vertices[second] + vertices[third];
      var material = 0;
      for (var index = 1; index < centers.length; index++) {
        if (center.dot(centers[index]) > center.dot(centers[material])) {
          material = index;
        }
      }
      topology.add((first, second, third, material));
    }

    for (var side = 0; side < 4; side++) {
      triangle(side, (side + 1) % 4, 4, resolution);
      triangle((side + 1) % 4, side, 5, resolution);
    }
    for (var index = 0; index < vertices.length; index++) {
      final point = vertices[index];
      vertices[index] =
          point *
          (.89 +
              .13 * random.nextDouble() +
              .061 * math.sin(point.east * 5 + point.up * 3) +
              .05 * math.cos(point.near * 6));
    }
    for (final (first, second, third, material) in topology) {
      final normal = (vertices[second] - vertices[first])
          .cross(vertices[third] - vertices[first])
          .normalized;
      final plate = _Plate(first, second, third, normal, material);
      plates.add(plate);
      void seam(int start, int end, int bit) {
        final key = edge(start, end);
        final neighbor = neighbors[key];
        if (neighbor == null) {
          neighbors[key] = plate;
        } else if (neighbor.material != material &&
            (neighbor.material + material) % 4 != 0) {
          plate.seams |= bit;
          neighbor.seams |= edge(neighbor.first, neighbor.second) == key
              ? 1
              : edge(neighbor.second, neighbor.third) == key
              ? 2
              : 4;
        }
      }

      seam(first, second, 1);
      seam(second, third, 2);
      seam(third, first, 4);
    }
    topology.clear();
    projected = Float32List(vertices.length * 3);
    mesh = _Triangles(plates.length);
  }

  final int resolution;
  final vertices = <_Vector>[];
  final topology = <(int, int, int, int)>[];
  final plates = <_Plate>[];
  final visible = <_Plate>[];
  late final Float32List projected;
  late final _Triangles mesh;
  final fissures = Path();

  void draw(Canvas canvas, _Scene scene, double seconds) {
    final yaw = seconds * 2.84, pitch = seconds * 1.63;
    final left = _Vector(math.cos(yaw), 0, math.sin(yaw));
    final up = _Vector(
      math.sin(yaw) * math.sin(pitch),
      math.cos(pitch),
      -math.cos(yaw) * math.sin(pitch),
    );
    final view = left.cross(up);
    for (var index = 0; index < vertices.length; index++) {
      final point = vertices[index];
      final depth = view.dot(point);
      final scale = 4.7 / (4.7 - depth);
      projected[3 * index] = left.dot(point) * scale;
      projected[3 * index + 1] = up.dot(point) * scale * .92;
      projected[3 * index + 2] = depth;
    }
    visible.clear();
    for (final plate in plates) {
      final normal = plate.normal;
      final facing = normal.dot(view);
      if (facing * 4.7 <= normal.dot(vertices[plate.first])) continue;
      final light = _unit(-.85 * normal.dot(left) - .52 * normal.dot(up));
      final edge = (1 - facing) * (1 - facing);
      final heat = _unit(
        .09 +
            .09 * math.sin(plate.material * 13) +
            light * light * .61 +
            edge +
            .042 * math.cos(seconds * 17 + plate.material),
      );
      plate.color =
          0xff000000 |
          ((28 + 221 * heat).round() << 16) |
          ((10 + 86 * heat * heat).round() << 8) |
          (18 + 14 * heat).round();
      plate.depth =
          projected[plate.first * 3 + 2] +
          projected[plate.second * 3 + 2] +
          projected[plate.third * 3 + 2];
      visible.add(plate);
    }
    visible.sort((first, second) => first.depth.compareTo(second.depth));
    fissures.reset();
    void seam(int first, int second) {
      fissures.moveTo(projected[first], projected[first + 1]);
      fissures.lineTo(projected[second], projected[second + 1]);
    }

    for (final plate in visible) {
      final first = plate.first * 3,
          second = plate.second * 3,
          third = plate.third * 3;
      mesh.point(projected[first], projected[first + 1], plate.color);
      mesh.point(projected[second], projected[second + 1], plate.color);
      mesh.point(projected[third], projected[third + 1], plate.color);
      if (plate.seams & 1 != 0) seam(first, second);
      if (plate.seams & 2 != 0) seam(second, third);
      if (plate.seams & 4 != 0) seam(third, first);
    }
    mesh.draw(canvas);
    final pen = scene.pen;
    canvas.drawPath(
      fissures,
      pen
        ..color = const Color(0x69ff2400)
        ..strokeWidth = .115,
    );
    canvas.drawPath(
      fissures,
      pen
        ..color = const Color(0xffff4804)
        ..strokeWidth = .047,
    );
    canvas.drawPath(
      fissures,
      pen
        ..color = const Color(0xffffd766)
        ..strokeWidth = .018 + .006 * math.sin(seconds * 19),
    );
  }
}
