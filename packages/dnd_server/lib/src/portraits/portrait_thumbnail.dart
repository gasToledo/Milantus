import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Anchos de miniatura que este servidor acepta generar.
///
/// La escalera existe porque el ancho lo pide el cliente y un valor libre
/// sería CPU y disco sin techo: cada valor distinto es una decodificación y un
/// archivo derivado más. Con estos ocho peldaños, el medallón más grande a
/// cualquier densidad de pantalla razonable cae a menos de un tercio por
/// encima del tamaño en que se dibuja, que es un reajuste que el filtrado del
/// navegador resuelve sin que se note.
///
/// Un ancho fuera de la lista no es un error: se sirve el original (ver
/// `PortraitBlobStore.read`). Servir de más es peor que servir a medida, pero
/// mucho mejor que dejar el medallón vacío por una discrepancia de tabla entre
/// el cliente y el servidor.
const List<int> portraitThumbnailWidths = [
  96,
  128,
  160,
  192,
  256,
  320,
  384,
  512,
];

/// Píxeles que se aceptan decodificar para hacer una miniatura.
///
/// El tamaño en bytes no acota la memoria: una WEBP de 44 bytes puede declarar
/// 16384 × 16384 y ocupar casi 500 MB al abrirse, y ese es el tope que trae el
/// paquete. Veinticinco millones dejan pasar una foto de celular de 24 MP; por
/// encima se sirve el original, igual que con un archivo roto.
const int _maxDecodedPixels = 25000000;

/// Reduce [original] a [width] píxeles de ancho y lo devuelve como PNG.
///
/// Devuelve `null` cuando la miniatura no aporta nada y hay que servir el
/// original: si [width] no es uno de los [portraitThumbnailWidths], si el
/// original es estático y ya es igual o más chico que [width] —agrandar acá
/// solo gastaría bytes, la nitidez no se inventa—, si supera
/// [_maxDecodedPixels] o si los bytes no se pueden decodificar.
///
/// Ese último caso es el que obliga a atrapar todo lo que tire el
/// decodificador, y no solo su `null`: los retratos se validan **por cabecera**
/// al guardarlos (ver `sniffPortraitImageType`), nunca decodificándolos, así
/// que un archivo truncado o mal formado recién se descubre acá. Un retrato
/// roto tiene que degradar a servir los bytes tal cual, no tumbar la petición.
///
/// El remuestreo es **promedio de área** (`Interpolation.average`), no cúbico.
/// La reducción típica acá es de 1024 a 192, unas cinco veces: a esa escala un
/// filtro cúbico muestrea unos pocos píxeles de origen por píxel de destino y
/// descarta el resto, que es exactamente el dentado que se quería sacar. El
/// promedio de área mira todos los píxeles que caen en el destino.
///
/// Un retrato animado (GIF, o WEBP o PNG con varios cuadros) da una miniatura
/// **estática**, hecha con su primer cuadro, y la da aunque no haga falta
/// achicarlo. Es una decisión de diseño: la animación se ve en el retrato
/// grande, y una lista de medallones animados a la vez sería ruido en la
/// pantalla y CPU en el navegador. Por eso se decodifica un solo cuadro
/// (`frame: 0`): sin eso, `copyResize` reduce todos los cuadros y `encodePng`
/// los guarda como un PNG animado, que el navegador también anima.
Uint8List? encodePortraitThumbnail(Uint8List original, int width) {
  if (!portraitThumbnailWidths.contains(width)) return null;

  try {
    // Es un estático del paquete y no un parámetro porque
    // `findDecoderForData` crea los decodificadores sin dejar pasarlo.
    img.Decoder.defaultMaxPixels = _maxDecodedPixels;
    final decoder = img.findDecoderForData(original);
    final info = decoder?.startDecode(original);
    if (decoder == null || info == null) return null;
    final decoded = decoder.decode(original, frame: 0);
    if (decoded == null) return null;
    if (decoded.width <= width) {
      return info.numFrames > 1 ? img.encodePng(decoded) : null;
    }

    final resized = img.copyResize(
      decoded,
      width: width,
      interpolation: img.Interpolation.average,
    );
    return img.encodePng(resized);
  } catch (_) {
    return null;
  }
}
