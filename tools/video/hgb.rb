# frozen_string_literal: true

# Emit a self-contained Bloodshot project. All times are frames at 30 fps.
require 'json'

CANVAS = [1920, 1080].freeze
PAPER = '#FFF2DC'
INK = '#261327'
RUBY = '#CE173D'
CORAL = '#FF836B'
DISPLAY = 'HelveticaNeue-Bold'
MONO = 'Menlo-Bold'
CUES = { title: 0, ruby: 72, blood: 168, native: 246, model: 336, endcard: 474 }.freeze
FINISH = 546

@film = { version: 1, rate: '30', size: CANVAS, markers: CUES, media: {}, groups: {}, clips: [],
          shutter_deg: 140, shutter_samples: 4 }

def keys(*poses)
  poses.map do |at, value, ease|
    key = { at: at, value: value }
    key.merge!(ease: 'bezier', bezier: ease) if ease
    key
  end
end

SNAP = [0.16, 0.84, 0.24, 1].freeze
TURN = [0.72, 0, 0.16, 1].freeze

def layer(id, from, to, media, rect: [0, 0, *CANVAS], motion: {}, parent: nil)
  @film[:media][id] = media
  clips = @film[:clips]
  clips << { id: id, src: id, track: clips.size, at: from, in: 0, duration: to - from,
             rect: rect, transform: motion, parent: parent }.compact
end

def type(id, text, x, cy, size, from, to, ink: INK, face: DISPLAY, track: -0.042, rise: 0)
  half = (size * 0.38).ceil * 2 # Bloodshot requires even pixel coordinates.
  media = { type: 'text', text: text, size: size, color: ink, font: face, align: 'left', tracking_em: track }
  if rise.positive?
    media[:animator] = { ty: size * 0.42, opacity: 0, selector: {
      shape: 'ramp_up', end: 0.45, offset: keys([0, -0.45], [rise, 1])
    } }
  end
  layer(id, from, to, media, rect: [x, cy - half, 1920 - x, half * 2])
end

def code(id, text, cy, size, from, to, ink: INK, x: 128, rise: 0)
  type(id, text, x, cy, size, from, to, face: MONO, track: 0, ink: ink, rise: rise)
end

def path(commands, **paint)
  { type: 'path', commands: commands, viewbox: CANVAS, **paint }
end

def polygon(points)
  [['M', *points.first], *points.drop(1).map { |p| ['L', *p] }, ['Z']]
end

# A travelling ink field turns the paper over for the executable and model.
layer('paper', 0, FINISH, { type: 'solid', color: PAPER })
layer('night', 234, 484, { type: 'solid', color: INK }, motion: {
  tx: keys([0, 1920, TURN], [16, 0], [232, 0, TURN], [250, -1920])
})

# The six leaves share the same folded geometry. Each follows a single continuous
# track: cut stone, two plus four, stacked layers, output, then back to stone.
def leaf_poses(i)
  delay = i * 2
  angle = i * 60 + 12
  rad = angle * Math::PI / 180
  dx, dy = Math.sin(rad), -Math.cos(rad)
  col, row = i.divmod(2)
  x = [1210, 1480, 1670][col]
  y = 540 + (row * 2 - 1) * 136
  # frame, x, y, clockwise angle, size, outgoing ease
  [
    [0, 1450 + dx * 218, 540 + dy * 218, angle - 42, 0.68, SNAP],
    [28 + delay, 1450 + dx * 169, 540 + dy * 169, angle, 1],
    [56 + delay, 1450 + dx * 161, 540 + dy * 161, angle, 1, TURN],
    [80 + delay, x, y, 180 * (i / 3), 0.76],
    [110 + delay, x, y, 180 * (i / 3), 0.76, TURN],
    [130 + delay, 1260 + col * 192, y, 180 * (i / 3), 0.76],
    [148 + delay, 1260 + col * 192, y, 180 * (i / 3), 0.76, TURN],
    [177 + delay, 1450, 328 + i * 84, 90 + 180 * (i / 3), 1.34],
    [220 + delay, 1450, 300 + i * 96, 90 + 180 * (i / 3), 1.34, TURN],
    [251 + delay, 1380 + dx * 161, 540 + dy * 161, angle, 1, SNAP],
    [283 + delay, 1450 + dx * 173, 540 + dy * 173, angle, 1.04],
    [313 + delay, 1450 + dx * 167, 540 + dy * 167, angle, 1, TURN],
    [338 + delay, 1450, 540, angle + 90, 0.001],
    [458 + delay, 1450, 540, angle + 90, 0.001, TURN],
    [484 + delay, 1450 + dx * 178, 540 + dy * 178, angle, 1.03, SNAP],
    [536, 1450 + dx * 161, 540 + dy * 161, angle, 1]
  ]
end

# Offset contours around the canvas centre so the group pivot is the fold.
6.times do |i|
  name = "fold.#{i}"
  poses = leaf_poses(i)
  curve = ->(index, origin = 0) { keys(*poses.map { |p| [p[0], (p[index] - origin).round(3), p[5]] }) }
  scale = curve.call(4)
  @film[:groups][name] = { transform: { tx: curve.call(1, 960), ty: curve.call(2, 540),
                                        rotation: curve.call(3), scale_x: scale, scale_y: scale } }
  top, left, right, bottom, hub = [[960, 380], [872, 540], [1048, 540], [960, 700], [960, 500]]
  bright, mid, deep, shade = [
    %w[#FFAB74 #FF543D #E2223E #A4093C],
    %w[#FF7859 #F52343 #BE0C43 #840D3B],
    %w[#FF543D #DC173E #97103F #5D1038]
  ][i % 3]
  { base: [[top, right, bottom, left], deep], light: [[top, left, hub], bright],
    edge: [[top, right, hub], mid], shadow: [[hub, right, bottom], shade] }.each do |part, (points, fill)|
    layer("#{name}.#{part}", 0, FINISH, path(polygon(points), fill: fill), parent: name)
  end
end

# A quiet running folio frames the change of scale between shots.
CUES.each_with_index do |(shot, start), i|
  stop = CUES.values[i + 1] || FINISH
  dark = %i[native model].include?(shot)
  ink = dark ? PAPER : INK
  accent = dark ? CORAL : RUBY
  label = ['RUBY COMPILER', 'RUBY SOURCE  /  six.rb', 'TYPED BLOOD', 'NATIVE EXECUTABLE', 'BOUNDED VALIDATION', 'RUBY COMPILER'][i]
  # The right edge crosses the wipe before the chapter name does.
  code("chapter.#{shot}", label, 104, 30, start, shot == :blood ? 244 : stop, ink: ink)
  left = { native: 240, endcard: 472 }.fetch(shot, start)
  right = { blood: 238, model: 470 }.fetch(shot, stop)
  code("folio.#{shot}", format('%02d / 06', i + 1), 104, 30, left, right, x: 1664, ink: ink)
  layer("rule.#{shot}", start, stop, { type: 'solid', color: accent }, rect: [128, 156, 1664, 4],
        motion: { anchor_x: 128, scale_x: keys([0, 0.025, SNAP], [24, 1]) })
end

# Opening and closing share a pose, so the wordmark and gem bookend the cut.
[[:title, 0, 72], [:close, 474, FINISH]].each do |id, start, stop|
  type("#{id}.logo", 'hgb', 104, 458, 414, start, stop, track: -0.067, rise: start.zero? ? 0 : 14)
  type("#{id}.tag", 'Ruby, ahead of time.', 128, 790, 78, start + 5, stop, rise: 19)
end
code('url', 'github.com/elcuervo/hgb', 950, 36, 490, FINISH, ink: RUBY, rise: 14)

# The reduction follows Ruby precedence. The Blood line is an excerpt of
# `hgb six.rb` for a file containing only `puts 2 + 2 * 2`.
type('source.title', 'Fold constants.', 120, 360, 116, 72, 168, rise: 14)
code('source.puts', 'puts', 574, 94, 72, 168, ink: RUBY)
code('source.add', '2 +', 574, 94, 72, 140, x: 412)
code('source.multiply', '2 * 2', 574, 94, 72, 112, x: 638)
code('source.four', '4', 574, 94, 112, 140, x: 638, rise: 5)
code('source.six', '6', 574, 94, 140, 168, x: 412, rise: 5)
[[638, 914, 84, 112], [412, 692, 115, 140]].each do |x, x2, start, stop|
  layer("source.underline.#{start}", start, stop,
        path([['M', x, 658], ['L', x2, 658]], stroke: RUBY, stroke_width: 8,
             trim_end: keys([0, 0, SNAP], [12, 100])))
end

type('blood.title', 'Emit typed Blood.', 120, 360, 108, 168, 242, rise: 14)
code('blood.binding', 'let t4:', 574, 88, 168, 242)
code('blood.type', 'i64', 574, 88, 174, 242, x: 552, ink: RUBY, rise: 9)
code('blood.value', '= 6', 574, 88, 168, 242, x: 764)

type('native.title', 'Run without Ruby.', 120, 336, 104, 246, 336, ink: PAPER, rise: 16)
code('native.build', '$ hgb six.rb -o six', 510, 62, 246, 336, ink: PAPER, rise: 18)
code('native.run', '$ ./six', 604, 62, 265, 336, ink: PAPER, rise: 10)
type('native.stdout', '6', 122, 790, 218, 278, 336, ink: CORAL, rise: 7)

# One mark per expression: 4 literals, 4*3*4 pairs, 4*3*4*3*4 triples.
# Rows of 24 keep the three populations visually distinct at full resolution.
[4, 48, 576].each_with_index do |count, n|
  (count / 24.0).ceil.times do |row|
    points = [count - row * 24, 24].min.times.flat_map do |col|
      x = 1174 + col * 26
      y = [236, 272, 334][n] + row * 26
      polygon([[x, y - 10], [x + 9, y], [x, y + 10], [x - 9, y]])
    end
    layer("model.#{n}.#{row}", 338 + [0, 4, 10][n] + row, 469 - row / 2,
          path(points, fill: [PAPER, '#FFAD72', '#F34155'][n]),
          motion: { opacity: keys([0, 0], [7, 1]), ty: keys([0, 48, SNAP], [15, 0]) })
  end
end

type('model.count', '628', 116, 354, 242, 336, 470, ink: CORAL, track: -0.016, rise: 15)
type('model.title', 'expressions', 126, 550, 106, 344, 470, ink: PAPER, rise: 12)
type('model.check', 'Output compared with CRuby.', 128, 708, 60, 352, 470, ink: PAPER, rise: 14)
code('model.values', '1–3 values from -1, 0, 1, 2', 830, 38, 360, 470, ink: PAPER, rise: 12)
code('model.ops', 'Operators: +  -  *', 894, 38, 364, 470, ink: PAPER, rise: 12)

puts JSON.pretty_generate(@film)
