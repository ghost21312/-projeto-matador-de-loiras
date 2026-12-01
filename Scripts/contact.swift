import AppKit
import Foundation
// Create a contact sheet from screenshots attached by XCTest.
let url=URL(fileURLWithPath:"Capturas",isDirectory:true)
let files=try FileManager.default.contentsOfDirectory(at:url,includingPropertiesForKeys:nil).sorted{$0.lastPathComponent<$1.lastPathComponent}
let images=files.compactMap{NSImage(contentsOf:$0)}.filter{$0.size.height>$0.size.width}
guard !images.isEmpty else{throw CocoaError(.fileNoSuchFile)}
let width=240,height=520
let canvas=NSImage(size:NSSize(width:width*images.count,height:height))
canvas.lockFocus()
NSColor.white.setFill();NSRect(origin:.zero,size:canvas.size).fill()
for (i,image) in images.enumerated(){image.draw(in:NSRect(x:i*width,y:0,width:width,height:height))}
canvas.unlockFocus()
let bitmap=NSBitmapImageRep(data:canvas.tiffRepresentation!)!
let data=bitmap.representation(using:.jpeg,properties:[.compressionFactor:0.66])!
try data.write(to:url.appendingPathComponent("MDL-simulador.jpg"))
if ProcessInfo.processInfo.environment["MDL_REVIEW_SCREENSHOTS"]=="1" {
    for (n,chunk) in stride(from:0,to:data.count,by:1800).enumerated(){
        print("MDL_CAPTURE_\(n) "+data[chunk..<min(chunk+1800,data.count)].base64EncodedString())
    }
}
