#if os(iOS)
import AVFoundation
import SwiftUI
import UIKit

/// Hosts the PiP controller's `AVSampleBufferDisplayLayer` in the live screen (S11 Decision 10).
/// PiP needs the layer in the view hierarchy; it sits as a 2 × 2 pt view behind the live content.
struct PiPLayerHost: UIViewRepresentable {
    let displayLayer: AVSampleBufferDisplayLayer

    func makeUIView(context: Context) -> LayerHostView {
        let view = LayerHostView()
        view.isUserInteractionEnabled = false
        view.hostedLayer = displayLayer
        return view
    }

    func updateUIView(_ uiView: LayerHostView, context: Context) {
        uiView.hostedLayer = displayLayer
    }

    final class LayerHostView: UIView {
        var hostedLayer: AVSampleBufferDisplayLayer? {
            didSet {
                guard hostedLayer !== oldValue else { return }
                oldValue?.removeFromSuperlayer()
                if let hostedLayer {
                    layer.addSublayer(hostedLayer)
                    setNeedsLayout()
                }
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            hostedLayer?.frame = bounds
        }
    }
}
#endif
