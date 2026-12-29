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
#if __has_include(<pxr/pxrns.h>)
# include <pxr/pxrns.h>
# include <Hgi/tokens.h>
# include <HgiMetal/hgi.h>
#else
# include <pxr/pxr.h>
# include <pxr/imaging/hgi/tokens.h>
# include <pxr/imaging/hgiMetal/hgi.h>
#endif

#include "HdAkari/renderBufferBridge.h"

#include <cstdint>

#import <Metal/Metal.h>

// Only swift-usd has HgiMetal::CreateExternalTexture, so any other OpenUSD copies instead.
#if !defined(AKARI_VANILLA_OPENUSD) && !__has_include(<pxr/pxrns.h>)
# define AKARI_VANILLA_OPENUSD 1
#endif

PXR_NAMESPACE_OPEN_SCOPE

namespace {

#if AKARI_VANILLA_OPENUSD

/// Copies float depth into a depth texture through a staging buffer.
void copyDepthThroughBuffer(id<MTLBlitCommandEncoder> blit, id<MTLTexture> source, id<MTLTexture> destination)
{
  static id<MTLBuffer> staging = nil;

  const NSUInteger rowBytes = source.width * sizeof(float);
  const NSUInteger imageBytes = rowBytes * source.height;
  if (!staging || staging.length < imageBytes || staging.device != source.device) {
#if !__has_feature(objc_arc)
    [staging release];
#endif
    staging = [source.device newBufferWithLength:imageBytes options:MTLResourceStorageModePrivate];
    staging.label = @"HdAkari depth AOV staging";
  }

  const MTLSize size = MTLSizeMake(source.width, source.height, 1);
  [blit copyFromTexture:source
            sourceSlice:0
            sourceLevel:0
           sourceOrigin:MTLOriginMake(0, 0, 0)
             sourceSize:size
               toBuffer:staging
      destinationOffset:0
 destinationBytesPerRow:rowBytes
destinationBytesPerImage:imageBytes];
  [blit copyFromBuffer:staging
           sourceOffset:0
      sourceBytesPerRow:rowBytes
    sourceBytesPerImage:imageBytes
             sourceSize:size
              toTexture:destination
       destinationSlice:0
       destinationLevel:0
      destinationOrigin:MTLOriginMake(0, 0, 0)];
}

/// Blits the native texture into the AOV's own Hgi texture.
void copyIntoAov(HdAkariRenderBuffer *renderBuffer, HgiMetal *hgi, uint64_t rawResource)
{
  HgiTextureHandle const &aov = renderBuffer->GetTextureHandle();
  if (!aov) return;

  id<MTLTexture> source = (__bridge id<MTLTexture>)reinterpret_cast<void *>(rawResource);
  id<MTLTexture> destination = (__bridge id<MTLTexture>)reinterpret_cast<void *>(aov->GetRawResource());
  if (!source || !destination || source == destination) return;

  // A blit never scales, so a texture that does not match the AOV is skipped.
  if (source.width != destination.width || source.height != destination.height ||
      source.sampleCount != destination.sampleCount) {
    return;
  }

  // Metal cannot blit LabGL's float depth into Hydra's depth texture, so a buffer goes between them.
  const bool depthFromColor = source.pixelFormat == MTLPixelFormatR32Float &&
                              destination.pixelFormat == MTLPixelFormatDepth32Float;
  if (source.pixelFormat != destination.pixelFormat && !depthFromColor) return;

  @autoreleasepool {
    id<MTLCommandBuffer> commands = [hgi->GetQueue() commandBuffer];
    commands.label = @"HdAkari AOV copy";

    id<MTLBlitCommandEncoder> blit = [commands blitCommandEncoder];
    if (depthFromColor) {
      copyDepthThroughBuffer(blit, source, destination);
    } else {
      [blit copyFromTexture:source toTexture:destination];
    }
    [blit endEncoding];

    [commands commit];
  }
}

#else

/// Adopts a zero copy Hgi wrap of the native texture as the AOV.
void wrapAsAov(HdAkariRenderBuffer *renderBuffer, HgiMetal *hgi, uint64_t rawResource)
{
  if (renderBuffer->Wraps(rawResource)) return;

  // The wrap is described from the AOV's own size and format, so the external texture must match it.
  HgiTextureDesc desc;
  desc.debugName = "HdAkari AOV (external)";
  desc.dimensions = GfVec3i((int)renderBuffer->GetWidth(), (int)renderBuffer->GetHeight(), 1);
  desc.format = HdAkariRenderBuffer::ToHgiFormat(renderBuffer->GetFormat());
  desc.layerCount = 1;
  desc.mipLevels = 1;
  desc.sampleCount = HgiSampleCount1;
  desc.usage = HgiTextureUsageBitsColorTarget | HgiTextureUsageBitsShaderRead;

  renderBuffer->SetWrappedTexture(hgi->CreateExternalTexture(desc, rawResource), rawResource);
}

#endif

}  // namespace

void
AkariRenderBufferSetExternalTexture(HdAkariRenderBuffer *renderBuffer, uint64_t rawResource)
{
  if (!renderBuffer || rawResource == 0) return;

  Hgi *hgi = renderBuffer->GetHgi();
  if (!hgi || hgi->GetAPIName() != HgiTokens->Metal) return;

#if AKARI_VANILLA_OPENUSD
  copyIntoAov(renderBuffer, static_cast<HgiMetal *>(hgi), rawResource);
#else
  wrapAsAov(renderBuffer, static_cast<HgiMetal *>(hgi), rawResource);
#endif
}

PXR_NAMESPACE_CLOSE_SCOPE
