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

import AkariCore

public extension Akari
{
  /// Live measurements of the render loop.
  struct RenderStats: Sendable, Equatable
  {
    /// The wall clock time per frame, averaged over the last second.
    public var frameMilliseconds: Double = 0

    /// The generated frames shown per second, on top of the rendered ones.
    public var generatedFramesPerSecond: Double = 0

    /// What became of the frames that generated ones were made for, over the last second.
    public var generation = ""

    /// The fraction of the viewport's size the frame rendered at before upscaling.
    public var renderScale: Float = 1

    /// The smoothed gpu time per frame that dynamic resolution steers by.
    public var gpuMilliseconds: Double = 0

    /// The detail instances pick their levels at, which is the recorded detail times the frame budget's scale.
    public var instanceDetail: Float = 1
    /// The times the still part of the scene was built again.
    public var staticBuilds = 0
    /// What upscaled the last frame, with the reason when MetalFX had to wait.
    public var upscaling = ""

    /// The gpu time of each pass, averaged over the last second. It is empty while pass timing is off.
    public var passTimes: [PassTime] = []

    /// What the shadow page store holds and restored.
    public var shadowPages = ShadowAtlas.PageStoreStats()

    /// Whether light probes in view are still capturing. Their faces cost the frame until they finish.
    public var probesBaking = false

    /// The frames rendered per second.
    public var framesPerSecond: Double
    {
      frameMilliseconds > 0 ? 1000.0 / frameMilliseconds : 0
    }

    public init()
    {}
  }

  /// A pass, and the gpu time it took per frame.
  struct PassTime: Sendable, Equatable
  {
    public var name: String
    public var milliseconds: Double
  }
}
