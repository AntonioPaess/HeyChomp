import AppKit

/// Luz suave por trás dos personagens.
enum CompanionGlow {
    private static let glow = makeGlowTexture()
    static func texture()->NSImage { glow }
    private static func makeGlowTexture()->NSImage {
        let img=NSImage(size:CGSize(width:512,height:512));img.lockFocus()
        let ctx=NSGraphicsContext.current!.cgContext
        let cs=CGColorSpaceCreateDeviceRGB()
        for (radius,alpha) in [(256.0,0.07),(256.0*2.6/4.2,0.18)] {
            let gradient=CGGradient(colorsSpace:cs,colors:[CGColor(red:1,green:1,blue:1,alpha:alpha),CGColor(red:1,green:1,blue:1,alpha:0)] as CFArray,locations:[0,1])!
            ctx.drawRadialGradient(gradient,startCenter:CGPoint(x:256,y:256),startRadius:0,endCenter:CGPoint(x:256,y:256),endRadius:radius,options:[])
        }
        img.unlockFocus();return img
    }
}
