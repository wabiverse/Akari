/* -----------------------------------------------------------------
 * :: :  A  K  A  R  I  :                                         ::
 * -----------------------------------------------------------------
 * Redistribution  and  use  in  source  and  binary  forms, with or
 * without  modification,  are permitted provided that the following
 * conditions are met:
 *
 * 1. Redistributions of source code must retain the above copyright
 *    notice, this list of conditions and the following disclaimer.
 *
 * 2. Redistributions  in  binary  form  must  reproduce  the  above
 *    copyright  notice,  this  list of conditions and the following
 *    disclaimer   in   the  documentation  and/or  other  materials
 *    provided with the distribution.
 *
 * 3. Neither the name of  the copyright holder nor the names of its
 *    contributors  may  be  used  to  endorse  or  promote products
 *    derived  from  this  software  without  specific prior written
 *    permission.
 *
 * THIS   SOFTWARE   IS   PROVIDED  BY  THE  COPYRIGHT  HOLDERS  AND
 * CONTRIBUTORS  "AS  IS"  AND  ANY  EXPRESS  OR IMPLIED WARRANTIES,
 * INCLUDING,   BUT  NOT  LIMITED  TO,  THE  IMPLIED  WARRANTIES  OF
 * MERCHANTABILITY   AND   FITNESS  FOR  A  PARTICULAR  PURPOSE  ARE
 * DISCLAIMED.   IN   NO   EVENT   SHALL  THE  COPYRIGHT  HOLDER  OR
 * CONTRIBUTORS  BE  LIABLE  FOR  ANY  DIRECT, INDIRECT, INCIDENTAL,
 * SPECIAL,  EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
 * LIMITED  TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF
 * USE,  DATA,  OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED
 * AND  ON  ANY  THEORY  OF  LIABILITY,  WHETHER IN CONTRACT, STRICT
 * LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN
 * ANY  WAY  OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
 * POSSIBILITY OF SUCH DAMAGE.
 *
 *                               Copyright (C) 2026 Wabi Foundation.
 *                                              All rights reserved.
 * -----------------------------------------------------------------
 *  . x x x . o o o . x x x . : : : .    o  x  o    . : : : .
 * ----------------------------------------------------------------- */

import Foundation

extension Kraken.Nodes.Library
{
  /// The nodes of a material. They are MaterialX and USD's own, so a material made of them looks the same wherever it is
  /// opened.
  static let material: [Kraken.Nodes.Design] = surfaces + pictures + patterns + colors + numbers + places + preview

  private typealias Design = Kraken.Nodes.Design
  private typealias Socket = Kraken.Nodes.Socket

  /// Every MaterialX node here gives one thing, by this name.
  private static let out = "out"
  private static let white = SIMD3<Double>(1, 1, 1)
  private static let black = SIMD3<Double>.zero
}

// MARK: surfaces

private extension Kraken.Nodes.Library
{
  static let surfaces: [Kraken.Nodes.Design] = [
    .init(id: "ND_open_pbr_surface_surfaceshader",
          title: "OpenPBR Surface",
          category: .surface,
          summary: "any solid surface: metal, plastic, glass, cloth or skin",
          inputs: [
            .color("base_color", "Color"),
            .number("base_metalness",
                    "Metal",
                    0,
                    in: 0 ... 1),
            .number("specular_roughness",
                    "Roughness",
                    0.3,
                    in: 0 ... 1),
            .number("specular_weight",
                    "Shine",
                    1,
                    in: 0 ... 1),
            .color("specular_color", "Shine Color", white),
            .number("specular_ior",
                    "Bend",
                    1.5,
                    in: 1 ... 3),
            .number("transmission_weight",
                    "Glass",
                    0,
                    in: 0 ... 1),
            .color("transmission_color", "Glass Color", white),
            .number("subsurface_weight",
                    "Skin",
                    0,
                    in: 0 ... 1),
            .color("subsurface_color", "Skin Color"),
            .number("fuzz_weight",
                    "Fuzz",
                    0,
                    in: 0 ... 1),
            .color("fuzz_color", "Fuzz Color", white),
            .number("fuzz_roughness",
                    "Fuzz Roughness",
                    0.5,
                    in: 0 ... 1),
            .number("coat_weight",
                    "Coat",
                    0,
                    in: 0 ... 1),
            .number("coat_roughness",
                    "Coat Roughness",
                    0,
                    in: 0 ... 1),
            .number("emission_luminance", "Glow", 0),
            .color("emission_color", "Glow Color", white),
            .number("geometry_opacity",
                    "Opacity",
                    1,
                    in: 0 ... 1),
            // a pattern in the opacity cuts holes where it is below this, and at zero it fades softly instead
            .number("opacityThreshold",
                    "Opacity Cutoff",
                    0.5,
                    in: 0 ... 1),
            .direction("geometry_normal", "Normal"),
          ],
          outputs: [.surface(out, "Surface")]),
    .init(id: "ND_standard_surface_surfaceshader",
          title: "Standard Surface",
          category: .surface,
          summary: "the surface that many older MaterialX looks are made with",
          inputs: [
            .number("base",
                    "Base",
                    1,
                    in: 0 ... 1),
            .color("base_color", "Color"),
            .number("metalness",
                    "Metal",
                    0,
                    in: 0 ... 1),
            .number("specular",
                    "Shine",
                    1,
                    in: 0 ... 1),
            .color("specular_color", "Shine Color", white),
            .number("specular_roughness",
                    "Roughness",
                    0.2,
                    in: 0 ... 1),
            .number("specular_IOR",
                    "Bend",
                    1.5,
                    in: 1 ... 3),
            .number("transmission",
                    "Glass",
                    0,
                    in: 0 ... 1),
            .color("transmission_color", "Glass Color", white),
            .number("sheen",
                    "Fuzz",
                    0,
                    in: 0 ... 1),
            .color("sheen_color", "Fuzz Color", white),
            .number("sheen_roughness",
                    "Fuzz Roughness",
                    0.3,
                    in: 0 ... 1),
            .number("coat",
                    "Coat",
                    0,
                    in: 0 ... 1),
            .number("coat_roughness",
                    "Coat Roughness",
                    0.1,
                    in: 0 ... 1),
            .number("emission", "Glow", 0),
            .color("emission_color", "Glow Color", white),
            .color("opacity", "Opacity", white),
            .direction("normal", "Normal"),
          ],
          outputs: [.surface(out, "Surface")]),
  ]
}

// MARK: pictures and patterns

private extension Kraken.Nodes.Library
{
  static let pictures: [Kraken.Nodes.Design] = [
    .init(id: "ND_image_color3",
          title: "Image",
          category: .texture,
          summary: "the colors of a picture",
          inputs: [
            .file("file", "File"),
            .color("default", "Without One", black),
            .place(),
          ],
          outputs: [.color(out, "Color")]),
    .init(id: "ND_image_float",
          title: "Mask Image",
          category: .texture,
          summary: "a picture read as one number, for roughness, metal and masks",
          inputs: [
            .file("file", "File"),
            .number("default", "Without One"),
            .place(),
          ],
          outputs: [.number(out, "Number")]),
    .init(id: "ND_image_vector3",
          title: "Normal Image",
          category: .texture,
          summary: "a picture of which way a surface faces, for a Normal Map",
          inputs: [
            .file("file", "File"),
            .vector("default", "Without One", SIMD3(0.5, 0.5, 1)),
            .place(),
          ],
          outputs: [.vector(out, "Vector")]),
  ]

  static let patterns: [Kraken.Nodes.Design] = [
    .init(id: "ND_noise2d_float",
          title: "Noise",
          category: .texture,
          summary: "soft bumps around the middle, to break up anything even",
          inputs: [
            .number("amplitude",
                    "Strength",
                    1,
                    in: 0 ... 2),
            .number("pivot",
                    "Middle",
                    0,
                    in: -1 ... 1),
            .place(),
          ],
          outputs: [.number(out, "Number")]),
    .init(id: "ND_fractal2d_float",
          title: "Layered Noise",
          category: .texture,
          summary: "noise on finer noise, for stone, rust and dirt",
          inputs: [
            .number("amplitude",
                    "Strength",
                    1,
                    in: 0 ... 2),
            .whole("octaves",
                   "Layers",
                   3,
                   in: 1 ... 10),
            .number("lacunarity",
                    "Finer By",
                    2,
                    in: 1 ... 4),
            .number("diminish",
                    "Fainter By",
                    0.5,
                    in: 0 ... 1),
            .place(),
          ],
          outputs: [.number(out, "Number")]),
    .init(id: "ND_worleynoise2d_float",
          title: "Cells",
          category: .texture,
          summary: "how far each spot is from the middle of its cell, for pebbles, scales and hammered metal",
          inputs: [
            .number("jitter",
                    "Uneven",
                    1,
                    in: 0 ... 1),
            .place(),
          ],
          outputs: [.number(out, "Number")]),
    .init(id: "ND_cellnoise2d_float",
          title: "Random Squares",
          category: .texture,
          summary: "a different number for every square, for tiles that aren't all alike",
          inputs: [.place()],
          outputs: [.number(out, "Number")]),
    .init(id: "ND_checkerboard_color3",
          title: "Checks",
          category: .texture,
          summary: "a board of two colors",
          inputs: [
            .color("color1", "One", white),
            .color("color2", "Other", black),
            .pair("uvtiling", "Squares", SIMD2(8, 8)),
            .pair("uvoffset", "Slide", .zero),
            .place(),
          ],
          outputs: [.color(out, "Color")]),
    .init(id: "ND_ramplr_color3",
          title: "Ramp Across",
          category: .texture,
          summary: "one color fading into another from left to right",
          inputs: [
            .color("valuel", "Left", black),
            .color("valuer", "Right", white),
            .place(),
          ],
          outputs: [.color(out, "Color")]),
    .init(id: "ND_ramptb_color3",
          title: "Ramp Down",
          category: .texture,
          summary: "one color fading into another from top to bottom",
          inputs: [
            .color("valuet", "Top", white),
            .color("valueb", "Bottom", black),
            .place(),
          ],
          outputs: [.color(out, "Color")]),
  ]
}

// MARK: colors and numbers

private extension Kraken.Nodes.Library
{
  static let colors: [Kraken.Nodes.Design] = [
    .init(id: "ND_constant_color3",
          title: "Color",
          category: .color,
          summary: "one color to use in several places",
          inputs: [.color("value", "Color")],
          outputs: [.color(out, "Color")]),
    .init(id: "ND_mix_color3",
          title: "Mix Colors",
          category: .color,
          summary: "goes from one color to another, such as by a mask",
          inputs: [
            .color("bg", "From", black),
            .color("fg", "To", white),
            .number("mix",
                    "Amount",
                    0.5,
                    in: 0 ... 1),
          ],
          outputs: [.color(out, "Color")]),
    .init(id: "ND_multiply_color3",
          title: "Multiply Colors",
          category: .color,
          summary: "tints or darkens one color by another",
          inputs: [
            .color("in1", "Color", white),
            .color("in2", "By", white),
          ],
          outputs: [.color(out, "Color")]),
    .init(id: "ND_add_color3",
          title: "Add Colors",
          category: .color,
          summary: "adds one color's light to another's",
          inputs: [
            .color("in1", "Color", black),
            .color("in2", "And", black),
          ],
          outputs: [.color(out, "Color")]),
    .init(id: "ND_hsvadjust_color3",
          title: "Hue And Saturation",
          category: .color,
          summary: "turns the hue and scales how strong and how bright a color is",
          inputs: [
            .color("in", "Color", white),
            .vector("amount", "Hue, Strength, Light", SIMD3(0, 1, 1)),
          ],
          outputs: [.color(out, "Color")]),
  ]

  static let numbers: [Kraken.Nodes.Design] = [
    .init(id: "ND_constant_float",
          title: "Number",
          category: .math,
          summary: "one number to use in several places",
          inputs: [.number("value", "Value", 1)],
          outputs: [.number(out, "Number")]),
    pair("ND_add_float",
         "Add",
         "one number and another",
         second: 0),
    pair("ND_subtract_float",
         "Subtract",
         "one number less another",
         second: 0),
    pair("ND_multiply_float",
         "Multiply",
         "one number times another",
         second: 1),
    pair("ND_divide_float",
         "Divide",
         "one number over another",
         second: 1),
    pair("ND_power_float",
         "Power",
         "raises a number, which pushes a mask toward its bright parts",
         second: 1),
    pair("ND_min_float",
         "Smaller",
         "the smaller of two numbers",
         second: 0),
    pair("ND_max_float",
         "Larger",
         "the larger of two numbers",
         second: 0),
    pair("ND_modulo_float",
         "Remainder",
         "what is left of one number after another goes into it, which repeats a pattern",
         second: 1),
    single("ND_floor_float",
           "Round Down",
           "the whole number below, which turns a slope into steps"),
    single("ND_absval_float",
           "Absolute",
           "a number without its sign, which mirrors a pattern about its middle"),
    .init(id: "ND_invert_float",
          title: "Invert",
          category: .math,
          summary: "swaps the bright and dark parts of a mask",
          inputs: [
            .number("in", "Number"),
            .number("amount", "From", 1),
          ],
          outputs: [.number(out, "Number")]),
    .init(id: "ND_mix_float",
          title: "Mix Numbers",
          category: .math,
          summary: "goes from one number to another",
          inputs: [
            .number("bg", "From", 0),
            .number("fg", "To", 1),
            .number("mix",
                    "Amount",
                    0.5,
                    in: 0 ... 1),
          ],
          outputs: [.number(out, "Number")]),
    .init(id: "ND_remap_float",
          title: "Remap",
          category: .math,
          summary: "moves numbers from one range to another, such as noise to a roughness",
          inputs: [
            .number("in", "Number"),
            .number("inlow", "From Low", 0),
            .number("inhigh", "From High", 1),
            .number("outlow", "To Low", 0),
            .number("outhigh", "To High", 1),
          ],
          outputs: [.number(out, "Number")]),
    .init(id: "ND_smoothstep_float",
          title: "Soft Step",
          category: .math,
          summary: "cuts a mask between two numbers, with a soft edge",
          inputs: [
            .number("in", "Number"),
            .number("low", "Low", 0),
            .number("high", "High", 1),
          ],
          outputs: [.number(out, "Number")]),
    .init(id: "ND_clamp_float",
          title: "Clamp",
          category: .math,
          summary: "keeps a number inside a range",
          inputs: [
            .number("in", "Number"),
            .number("low", "Low", 0),
            .number("high", "High", 1),
          ],
          outputs: [.number(out, "Number")]),
  ]

  static func single(_ id: String,
                     _ title: String,
                     _ summary: String) -> Kraken.Nodes.Design
  {
    .init(id: id,
          title: title,
          category: .math,
          summary: summary,
          inputs: [.number("in", "Number")],
          outputs: [.number(out, "Number")])
  }

  static func pair(_ id: String,
                   _ title: String,
                   _ summary: String,
                   second: Double) -> Kraken.Nodes.Design
  {
    .init(id: id,
          title: title,
          category: .math,
          summary: summary,
          inputs: [
            .number("in1", "First"),
            .number("in2", "Second", second),
          ],
          outputs: [.number(out, "Number")])
  }
}

// MARK: where and how

private extension Kraken.Nodes.Library
{
  static let places: [Kraken.Nodes.Design] = [
    .init(id: "ND_texcoord_vector2",
          title: "UV",
          category: .input,
          summary: "where each spot is on the mesh's uvs",
          outputs: [.pair(out, "UV")]),
    .init(id: placing,
          title: "Place",
          category: .input,
          summary: "sizes, turns and slides a picture or pattern",
          inputs: [
            .place(),
            .pair("scale", "Size", SIMD2(1, 1)),
            .number("rotate", "Turn", 0),
            .pair("offset", "Slide", .zero),
            .pair("pivot", "Middle", .zero),
          ],
          outputs: [.pair(out, "UV")]),
    .init(id: "ND_separate2_vector2",
          title: "Split UV",
          category: .input,
          summary: "how far across and how far up each spot is, as two numbers",
          inputs: [.place("in")],
          outputs: [
            .number("outx", "Across"),
            .number("outy", "Up"),
          ]),
    .init(id: "ND_combine2_vector2",
          title: "Join UV",
          category: .input,
          summary: "makes a place on a pattern out of how far across and how far up it is",
          inputs: [
            .number("in1", "Across"),
            .number("in2", "Up"),
          ],
          outputs: [.pair(out, "UV")]),
    .init(id: "ND_normalmap_float",
          title: "Normal Map",
          category: .surface,
          summary: "makes a surface look shaped by a normal image",
          inputs: [
            .vector("in", "Image", SIMD3(0.5, 0.5, 1)),
            .number("scale",
                    "Strength",
                    1,
                    in: 0 ... 4),
          ],
          outputs: [.direction(out, "Normal")]),
    .init(id: "ND_bump_vector3",
          title: "Bump",
          category: .surface,
          summary: "makes a surface look shaped by a mask or pattern",
          inputs: [
            .number("height", "Height"),
            .number("scale",
                    "Strength",
                    1,
                    in: 0 ... 4),
          ],
          outputs: [.direction(out, "Normal")]),
  ]

  /// USD's own small set, which most files that come from elsewhere are made of.
  static let preview: [Kraken.Nodes.Design] = [
    .init(id: "UsdPreviewSurface",
          title: "Preview Surface",
          category: .preview,
          summary: "the plain surface that everything that opens USD can draw",
          inputs: [
            .color("diffuseColor", "Color", SIMD3(0.18, 0.18, 0.18)),
            .number("metallic",
                    "Metal",
                    0,
                    in: 0 ... 1),
            .number("roughness",
                    "Roughness",
                    0.5,
                    in: 0 ... 1),
            .number("opacity",
                    "Opacity",
                    1,
                    in: 0 ... 1),
            .number("opacityThreshold",
                    "Cut Out Below",
                    0,
                    in: 0 ... 1),
            .number("ior",
                    "Bend",
                    1.5,
                    in: 1 ... 3),
            .number("clearcoat",
                    "Coat",
                    0,
                    in: 0 ... 1),
            .number("clearcoatRoughness",
                    "Coat Roughness",
                    0.01,
                    in: 0 ... 1),
            .color("emissiveColor", "Glow", black),
            .direction("normal", "Normal"),
          ],
          outputs: [.surface("surface", "Surface")]),
    .init(id: "UsdUVTexture",
          title: "Preview Image",
          category: .preview,
          summary: "a picture for a Preview Surface",
          inputs: [
            .file("file", "File"),
            .place("st"),
          ],
          outputs: [
            .color("rgb", "Color"),
            .number("r", "Red"),
            .number("g", "Green"),
            .number("b", "Blue"),
            .number("a", "Alpha"),
          ]),
    .init(id: "UsdPrimvarReader_float2",
          title: "Preview UV",
          category: .preview,
          summary: "the uvs that a Preview Image goes by",
          inputs: [.text("varname", "Name", "st")],
          outputs: [.pair("result", "UV")]),
  ]
}

// MARK: fitting things together

extension Kraken.Nodes.Library
{
  /// The node that sizes and turns uvs, which has none of its own to start from.
  static let placing = "ND_place2d_vector2"

  /// Turns one kind of value into another. They are put in on their own where a wire needs one.
  static let converters: [Kraken.Nodes.Design] = [
    converter("ND_convert_float_color3", .number, .color),
    converter("ND_convert_float_vector3", .number, .vector),
    converter("ND_convert_float_vector2", .number, .pair),
    converter("ND_convert_integer_float", .whole, .number),
    converter("ND_convert_color3_vector3", .color, .vector),
    converter("ND_convert_vector3_color3", .vector, .color),
    converter("ND_convert_vector3_vector2", .vector, .pair),
    converter("ND_convert_vector2_vector3", .pair, .vector),
    converter("ND_extract_color3", .color, .number),
    converter("ND_extract_vector3", .vector, .number),
    converter("ND_extract_vector2", .pair, .number),
  ]

  /// The node that has to go between two sockets of a material, or nil when a wire can go straight across.
  static func converter(from: Kraken.Nodes.Kind,
                        to: Kraken.Nodes.Kind) -> Kraken.Nodes.Design?
  {
    from == to ? nil : converters.first { $0.inputs[0].kind == from && $0.outputs[0].kind == to }
  }

  private static func converter(_ id: String,
                                _ from: Kraken.Nodes.Kind,
                                _ to: Kraken.Nodes.Kind) -> Kraken.Nodes.Design
  {
    .init(id: id,
          title: "To \(to.rawValue.capitalized)",
          category: .math,
          summary: "turns a \(from.rawValue) into a \(to.rawValue)",
          inputs: [
            Kraken.Nodes.Socket(name: "in",
                                title: from.rawValue.capitalized,
                                kind: from,
                                fallback: from.empty),
          ],
          outputs: [
            Kraken.Nodes.Socket(name: "out",
                                title: to.rawValue.capitalized,
                                kind: to),
          ])
  }
}

// MARK: sockets of a material

private extension Kraken.Nodes.Socket
{
  static func surface(_ name: String,
                      _ title: String) -> Self
  {
    Self(name: name,
         title: title,
         kind: .surface)
  }

  static func file(_ name: String,
                   _ title: String) -> Self
  {
    Self(name: name,
         title: title,
         kind: .file,
         fallback: .text(""))
  }

  static func pair(_ name: String,
                   _ title: String,
                   _ fallback: SIMD2<Double> = .zero) -> Self
  {
    Self(name: name,
         title: title,
         kind: .pair,
         fallback: .vector(SIMD3(fallback, 0)))
  }

  /// Takes uvs, and goes by the mesh's own while nothing is wired in.
  static func place(_ name: String = "texcoord") -> Self
  {
    Self(name: name,
         title: "UV",
         kind: .pair)
  }

  /// Takes the way a surface faces, which is the mesh's own while nothing is wired in.
  static func direction(_ name: String,
                        _ title: String) -> Self
  {
    Self(name: name,
         title: title,
         kind: .vector)
  }
}
