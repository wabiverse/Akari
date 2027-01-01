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

extension Kraken
{
  /// What each setting does, for the tooltips of the ones that aren't described by a schema or by the panel that shows
  /// them.
  @MainActor
  enum PropertyNotes
  {
    /// Returns what a property does, by its attribute if it edits one and by its name if it doesn't.
    static func summary(_ help: PropertyHelp) -> String
    {
      guard help.dataPath.contains(".") else { return settings[help.name] ?? "" }

      let attribute = String(help.dataPath[help.dataPath.index(after: help.dataPath.firstIndex(of: ".")!)...])
      return attributes[attribute] ?? WorldState.scriptValues[attribute].flatMap { world[$0] } ?? ""
    }

    /// The render settings that a scene keeps, by attribute.
    private static let attributes = [
      "akari:renderSamples": "How many times a final render samples each pixel. More gives a cleaner image and takes longer",
      "akari:subdivision": "How many times subdivision surfaces are smoothed in the viewport",
      "akari:renderSubdivision": "How many times subdivision surfaces are smoothed in a final render",
      "akari:shadow:maxDistance": "How far from the camera the sun casts shadows",
      "akari:ssr:maxRoughness": "The roughest surface that still reflects what is on screen. Rougher ones reflect the light around them instead",
      "akari:bloom:threshold": "How bright something has to be before it glows",
      "akari:bloom:smoothness": "How softly the glow fades in around the threshold",
      "akari:bloom:maximum": "The brightest a highlight can be when it glows, which keeps tiny bright spots from flaring",
      "akari:bloom:strength": "How strong the glow around bright areas is",
      "akari:bloom:saturation": "How colorful the glow is",
      "akari:bloom:streaks": "How far bright lights smear into streaks across the lens",
      "akari:bloom:ghosts": "How strongly bright lights bounce inside the lens and leave ghosts across the frame",
      "akari:vignette:strength": "How much light the corners of the frame lose, the way they do through a lens",
      "akari:vignette:softness": "How far in from the corners the darkening reaches",
      "akari:dof:maxSize": "The widest the blur can get, in pixels of a frame 1920 pixels wide",
      "akari:title:size": "How tall the capitals or the picture are, as a share of the frame's height",
      "akari:title:tracking": "The extra room between letters, as a share of their height",
      "akari:title:x": "Where its middle sits, from 0 at the left of the frame to 1 at the right",
      "akari:title:y": "Where its middle sits, from 0 at the bottom of the frame to 1 at the top",
      "akari:title:color": "The color it is drawn in",
      "akari:title:opacity": "How solid it is. Key it to fade the title in and out",
      "gain": "How loud it is, where 1 is as it was recorded. Key it to fade the sound in and out",
      "akari:audio:reach": "How close the camera hears it at its full loudness. Past that it gets half as loud each time the distance doubles",
      "akari:exposure": "How bright the image is, in stops. Each stop doubles the light",
      "akari:autoExposure:strength": "How much of the way it goes toward an evenly exposed frame. Lower it to keep a night darker than a day",
      "akari:autoExposure:speed": "How fast the exposure follows a change in the light",
      "akari:autoExposure:minimum": "The most it darkens a bright frame, in stops",
      "akari:autoExposure:maximum": "The most it brightens a dark frame, in stops",
      "akari:gamma": "Lightens or darkens the middle tones and leaves black and white alone",
      "akari:lightning:rate": "How many times lightning strikes in a minute. It strikes while the timeline or a game plays",
      "akari:lightning:strength": "How much brighter than the moon a strike is",
      "akari:lightning:azimuth": "Turns the storm around the horizon",
      "akari:lightning:spread": "How far to either side of the middle of the storm the strikes land",
      "akari:sky:light": "How much the sky lights the scene, without changing how bright the sky looks",
      "akari:volume:hazeStart": "How far away the haze starts to thicken. What stands nearer keeps its contrast",
    ]

    /// The values of the world, by their names in the scripting module.
    private static let world = [
      "sunHeight": "How high the sun is. Below zero it has set, and the sky turns to night",
      "sunAngle": "How large the sun looks in the sky. A larger sun casts softer shadows",
      "sunAzimuth": "Turns the sun and the moon around the horizon",
      "moonHeight": "How high the moon rides at midnight",
      "moonStrength": "How bright the moon and the night sky are. 1 is a full moon",
      "moonTemperature": "The color of the moonlight. A higher temperature is bluer",
      "cloudCoverage": "How much of the sky the clouds cover",
      "cloudAltitude": "How high the clouds are",
      "cloudSize": "How wide the clouds are",
      "cloudDensity": "How thick the clouds are, which decides how much light gets through them",
      "cloudSoftness": "How soft the edges of the clouds are",
      "cloudTear": "How much the wind tears at the edges of the clouds",
      "cloudDrift": "How far the clouds have drifted. Animate it to blow them across the sky",
      "cloudShadows": "How dark the shadows the clouds cast are",
      "cloudGlow": "How brightly the clouds glow around the sun or the moon",
      "cloudDetail": "How much fine billow the clouds have up close. 0 keeps them soft",
      "clouds": "Draws a layer of cloud across the sky",
      "density": "How thick the fog is",
      "anisotropy": "Which way the fog scatters light. Above zero it glows when you look toward a light",
      "maxDistance": "How far from the camera the fog reaches",
    ]

    /// The settings that aren't kept on the stage, by the name their control shows.
    private static let settings = [
      // Rendering.
      "Render Engine": "What draws the scene",
      "Quality": "Picks how much the renderer does at once, from fast enough for a phone up to every feature",
      "Samples": "How many samples the viewport blends into a still image. More gives smoother edges and takes longer to settle",
      "Upscaler": "How a frame drawn at a lower resolution is brought up to full size",
      "Supersampling": "Draws the frame larger and scales it down, which gives finer detail and takes longer",
      "Shadows": "Lets the sun and the lights cast shadows",
      "Clipmap LOD Bias": "Trades the sharpness of the sun's shadows for speed. Lower is sharper, higher is faster",
      "Raytracing": "Traces rays through the scene for shadows and reflections, where the graphics chip can",
      "Auto Exposure": "Brightens dark frames and darkens bright ones, the way an eye gets used to the light. The exposure above is added to it",
      "Bloom": "Makes bright areas glow the way they do through a lens",
      "Tint": "The color laid over the glow",
      "Depth of Field": "Blurs what is out of focus, using the camera's f stop",
      "Focus Object": "Keeps this object sharp as it or the camera moves",
      "View": "How the light in the scene is turned into the colors on your screen",
      "Look": "A grade laid over the view, such as more contrast",

      // The world.
      "Sky": "Lights the scene with a sky, its sun and its moon",
      "Sky Color": "The color laid over the sky and the light it gives",
      "Clouds": "Draws a layer of cloud across the sky",
      "Volume": "Fills the scene with fog that light shines through",

      // Output.
      "Resolution X": "How wide the image is, in pixels",
      "Y": "How tall the image is, in pixels",
      "%": "Scales the resolution, so a test render can be smaller",
      "Frame Rate": "How many frames play each second",
      "Playback Speed": "How fast playback runs compared to the frame rate",
      "FPS": "How many frames play each second, before it is divided by the base",
      "Base": "What the frames per second are divided by, for rates such as 29.97",
      "Frame Start": "The first frame of the animation",
      "Start": "The first frame of the animation",
      "End": "The last frame of the animation",
      "Step": "Renders every frame when it is 1, every second frame when it is 2, and so on",
      "Frame": "The frame on screen. Drag it or type a number to move through time",
      "Output Path": "Where renders are saved",
      "File Extensions": "Adds the format's extension to the names of the files",
      "Media Type": "Whether an animation is saved as a video or as an image for each frame",
      "Container": "The kind of video file",
      "Video Codec": "How the picture in the video is compressed",
      "Audio Codec": "How the sound in the video is compressed",
      "File Format": "The kind of image file",
      "Color": "The channels each image keeps, from grey alone to color with transparency",
      "Color Depth": "How many bits each channel keeps. More holds smoother gradients and makes larger files",
      "Overwrite": "Replaces frames that were already rendered. Turn it off to keep them and render only the missing ones",
      "Placeholders": "Saves an empty file as each frame starts, so several computers can share one render",
      "Camera": "The camera that the render looks through",

      // Remeshing and bevels.
      "Faces": "About how many faces the new mesh has",
      "Sharp Angle": "Keeps an edge crisp where the surface turns by more than this",
      "Curvature": "How much smaller the faces get where the surface curves",
      "Smoothing": "How many times the new faces are evened out",
      "Time Limit": "How long the remesh may take before it stops with the best it has",
      "Pure Quads": "Uses only faces with four sides",
      "Ratio": "How much of the triangles to keep",
      "Triangles": "How many triangles to aim for. At zero the ratio decides",
      "Max Deviation": "How far the surface may move, as a share of the size of the mesh. It stops here even when it has more triangles than asked for",
      "Bone Columns": "How many bones lie side by side across the garment",
      "Bone Rows": "How many bones lie below each other down the garment",
      "Ease In": "How far from its pins the garment is free to swing all the way",
      "Width Type": "What the width of the bevel measures",
      "Width": "How wide the bevel is",
      "Segments": "How many faces go across the bevel. More makes it rounder",
      "Profile": "The shape of the bevel, from cut in through flat to rounded out",
      "Vertices Only": "Bevels the corners and leaves the edges alone",
      "Clamp Overlap": "Stops the bevel before it runs into itself",
      "Show in Renders": "Applies the modifier in final renders",

      // Brushes.
      "Size": "How large the brush is",
      "Strength": "How strongly the brush works",
      "Symmetry": "Does the same on the other side of the model",
      "Brush": "What the brush does to the clay",
      "Direction": "Whether the brush builds the clay up or cuts into it",
      "Falloff": "How the brush fades from its middle to its edge",
      "Stabilizer": "Steadies the stroke by letting it trail behind the pointer",
      "Pressure Size": "Lets the pen's pressure set the size of the brush",
      "Pressure Strength": "Lets the pen's pressure set the strength of the brush",
      "While Sculpting": "Paints with the brush color as you sculpt",
      "Mirror X": "Does the same on the other side, left to right",
      "Mirror Y": "Does the same on the other side, top to bottom",
      "Mirror Z": "Does the same on the other side, front to back",
      "Painted Backdrop": "Paints brush strokes behind the sculpt instead of a plain color",
      "Brushwork": "How much the strokes in the backdrop show",
      "Stroke Scale": "How large the strokes in the backdrop are",

      // Sounds.
      "In the Scene": "Hears it from where it stands, louder up close and from its own side. Turn it off for music and narration",
      "Plays": "Whether it plays once or goes round, and what makes it stop",
      "Start Frame": "The frame it starts on",
      "End Frame": "The frame it is cut off at",
      "Skip": "How much of the start of the file is left out. A sound that goes round only skips it the first time",

      // Posing.
      "IK": "Moves the limb by its end, and bends the bones above it to follow",
      "Pull Whole Body": "Lets the rest of the body follow the bone you drag",
      "Plant Feet": "Keeps the feet where they stand while the body moves",
      "Step Over": "How far a standing foot may slide in the clip before it takes a step instead",
      "Step Height": "How high the feet lift in the steps that take the place of a slide",
      "Body Weight": "How much the body sinks as a foot lands and leans over the foot it stands on",
      "Keep Stance": "Holds both feet where they start and end, for a blow that only rocks the body",
      "Stiffness": "How much the body resists the pull",
      "Ease Over": "How many frames on either side a changed pose eases into, for clips keyed on every frame",
      "Plant For": "How many frames a planted hand or foot stays where it is",
      "Plant": "How many frames a planted hand or foot stays where it is",
      "Keep Balance": "Shifts the hips so the body stays over its feet",
      "Joint Limits": "Stops the joints from bending further than a body can",
      "Hold Head Level": "Keeps the head looking the same way while the body moves",
      "Between": "Where the new pose falls between the one before it and the one after it",
      "Swing While Posing": "Lets hair, cloth and tails swing while you pose",
      "Loop Clip": "Starts the clip over when it ends",
      "Ghosts": "How many poses before and after this frame are shown",
      "Every": "How many frames apart the ghosts are",
      "Bone Opacity": "How solid the bones look over the character",
      "Bone Width": "How thick the bones look",
      "Bones": "The color of the bones",
      "Shows Frame": "The moment of the animation this frame shows. Change it to hold, speed up or slow down the motion",
      "Speed From Here": "How fast the animation runs from this frame on",
      "Blend": "How much of the saved pose is laid over the current one",
      "Picked Branch Only": "Lays the saved pose over the picked bone and the ones below it, and leaves the rest alone",
      "New Clip": "The name of the clip that baking makes",
    ]
  }
}
