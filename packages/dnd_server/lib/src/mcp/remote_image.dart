import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../portraits/portrait_image_type.dart';
import 'mcp_handler.dart';

/// Baja la imagen de una dirección que eligió un asistente.
typedef FetchImageFn = Future<Uint8List> Function(Uri url, int maxBytes);

const _timeout = Duration(seconds: 20);
const _maxRedirects = 3;

/// El mismo mensaje para una dirección interna, un nombre que no resuelve y
/// una conexión rechazada: distinguirlos dejaría mapear la red del servidor.
const _unreachable = McpToolError(
  'No se pudo bajar la imagen. Tiene que ser una dirección https pública que '
  'abra el archivo directamente, sin iniciar sesión.',
);

/// Baja una imagen pública por https, con tope de tamaño y de tiempo.
///
/// La dirección la escribe el modelo, que pudo sacarla de cualquier página, y
/// el servidor comparte red con Postgres y Zitadel: sin control sería una
/// forma de hacerle pedir cosas a la red interna (SSRF). Por eso el nombre se
/// resuelve acá y se conecta **a la misma IP que se comprobó** (volver a
/// resolverlo dejaría cambiarla en el medio), y cada redirección pasa por el
/// mismo camino.
Future<Uint8List> fetchRemoteImage(Uri url, int maxBytes) async {
  final client = HttpClient()
    // Un proxy del entorno resolvería el nombre por su cuenta.
    ..findProxy = ((_) => 'DIRECT')
    ..connectionFactory = (uri, _, _) async {
      final addresses = await InternetAddress.lookup(uri.host);
      final public = addresses.where(isPublicAddress).toList();
      if (public.isEmpty) throw _unreachable;
      // IPv4 primero: el contenedor puede no tener salida por IPv6 aunque el
      // nombre resuelva a una.
      final target = public.firstWhere(
        (a) => a.type == InternetAddressType.IPv4,
        orElse: () => public.first,
      );
      // La dirección que devuelve `lookup` conserva el nombre: el certificado
      // se valida contra él y no contra la IP.
      return SecureSocket.startConnect(target, uri.port);
    };
  try {
    return await _download(client, url, maxBytes).timeout(_timeout);
  } on McpToolError {
    rethrow;
  } on Exception {
    throw _unreachable;
  } finally {
    client.close(force: true);
  }
}

Future<Uint8List> _download(HttpClient client, Uri url, int maxBytes) async {
  for (var hop = 0; hop <= _maxRedirects; hop++) {
    if (!url.isScheme('https') || url.host.isEmpty) throw _unreachable;
    final request = await client.getUrl(url)
      ..followRedirects = false
      ..headers.set(HttpHeaders.userAgentHeader, 'milantus')
      ..headers.set(HttpHeaders.acceptHeader, 'image/*');
    final response = await request.close();
    final location = response.headers.value(HttpHeaders.locationHeader);
    if (response.isRedirect && location != null) {
      url = url.resolve(location);
      continue;
    }
    if (response.statusCode != HttpStatus.ok) {
      throw McpToolError(
        'El sitio de la imagen respondió ${response.statusCode}.',
      );
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      bytes.add(chunk);
      // Se corta acá y no por `content-length`, que el sitio puede omitir.
      if (bytes.length > maxBytes) {
        throw McpToolError(
          'La imagen supera el máximo de ${maxBytes ~/ (1024 * 1024)} MB.',
        );
      }
    }
    final image = bytes.takeBytes();
    if (sniffPortraitImageType(image) == null) {
      throw const McpToolError(
        'La dirección no abre una imagen PNG, JPEG, WebP o GIF. Tiene que ser '
        'la del archivo, no la de la página que lo muestra.',
      );
    }
    return image;
  }
  throw _unreachable;
}

/// Si [address] es de internet y no de una red privada, local o reservada.
bool isPublicAddress(InternetAddress address) {
  final b = address.rawAddress;
  if (address.type == InternetAddressType.IPv6) {
    // Solo unicast global (2000::/3), que ya deja afuera loopback, enlace
    // local, privadas y las IPv4 mapeadas. 2001:0::/32 (Teredo) y 2002::/16
    // (6to4) están adentro pero llevan una IPv4 cualquiera embebida.
    return (b[0] & 0xE0) == 0x20 &&
        !(b[0] == 0x20 && b[1] == 0x02) &&
        !(b[0] == 0x20 && b[1] == 0x01 && b[2] == 0 && b[3] == 0);
  }
  if (address.type != InternetAddressType.IPv4) return false;
  return !(b[0] == 0 ||
      b[0] == 10 ||
      b[0] == 127 ||
      b[0] >= 224 ||
      (b[0] == 100 && (b[1] & 0xC0) == 64) ||
      (b[0] == 169 && b[1] == 254) ||
      (b[0] == 172 && (b[1] & 0xF0) == 16) ||
      (b[0] == 192 && b[1] == 168) ||
      (b[0] == 192 && b[1] == 0 && b[2] == 0) ||
      (b[0] == 198 && (b[1] & 0xFE) == 18));
}
