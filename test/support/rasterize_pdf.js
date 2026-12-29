// Renders every page of a PDF to PNG with macOS PDFKit.
// Usage: osascript -l JavaScript rasterize_pdf.js in.pdf out_prefix dpi
ObjC.import('Quartz');
ObjC.import('AppKit');

function run(argv) {
  const [input, prefix, dpi] = argv;
  const doc = $.PDFDocument.alloc.initWithURL($.NSURL.fileURLWithPath(input));
  const scale = Number(dpi) / 72;
  for (let i = 0; i < doc.pageCount; i++) {
    const page = doc.pageAtIndex(i);
    const box = page.boundsForBox($.kPDFDisplayBoxMediaBox);
    const w = Math.round(box.size.width * scale);
    const h = Math.round(box.size.height * scale);
    const rep = $.NSBitmapImageRep.alloc
      .initWithBitmapDataPlanesPixelsWidePixelsHighBitsPerSampleSamplesPerPixelHasAlphaIsPlanarColorSpaceNameBytesPerRowBitsPerPixel(
        null, w, h, 8, 4, true, false, $.NSDeviceRGBColorSpace, 0, 0);
    const context = $.NSGraphicsContext.graphicsContextWithBitmapImageRep(rep);
    const cg = context.CGContext;
    $.CGContextSetRGBFillColor(cg, 1, 1, 1, 1);
    $.CGContextFillRect(cg, $.CGRectMake(0, 0, w, h));
    $.CGContextScaleCTM(cg, scale, scale);
    page.drawWithBoxToContext($.kPDFDisplayBoxMediaBox, cg);
    const png = rep.representationUsingTypeProperties(
      $.NSBitmapImageFileTypePNG, $.NSDictionary.dictionary);
    png.writeToFileAtomically(`${prefix}${i + 1}.png`, true);
  }
  return String(doc.pageCount);
}
