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

public extension Akari.Color
{
  /// The AgX looks, which are graded in AgX's log space ahead of its curve.
  enum Look: String, Sendable, CaseIterable, CustomStringConvertible
  {
    case none = "None"
    case punchy = "Punchy"
    case greyscale = "Greyscale"
    case veryHighContrast = "VeryHighContrast"
    case highContrast = "HighContrast"
    case mediumHighContrast = "MediumHighContrast"
    case baseContrast = "BaseContrast"
    case mediumLowContrast = "MediumLowContrast"
    case lowContrast = "LowContrast"
    case veryLowContrast = "VeryLowContrast"

    public var description: String
    {
      switch self
      {
        case .none: "None"
        case .punchy: "Punchy"
        case .greyscale: "Greyscale"
        case .veryHighContrast: "Very High Contrast"
        case .highContrast: "High Contrast"
        case .mediumHighContrast: "Medium High Contrast"
        case .baseContrast: "Base Contrast"
        case .mediumLowContrast: "Medium Low Contrast"
        case .lowContrast: "Low Contrast"
        case .veryLowContrast: "Very Low Contrast"
      }
    }

    /// Creates a look from its name, like agx punchy, or returns nil when the name matches none.
    public init?(lookName: String)
    {
      let name = lookName.hasPrefix("AgX - ") ? String(lookName.dropFirst(6)) : lookName
      guard let look = Self.allCases.first(where: { $0.description == name }) else { return nil }
      self = look
    }
  }
}
