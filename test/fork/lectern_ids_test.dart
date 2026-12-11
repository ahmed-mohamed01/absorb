import 'package:absorb/services/fork/lectern_ids.dart';
import 'package:absorb/services/oidc_service.dart';
import 'package:absorb/services/setup_link_service.dart';
import 'package:absorb/services/tv_pairing.dart';
import 'package:absorb/services/fork/book_share_link.dart';
import 'package:absorb/widgets/absorb_wave_icon.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the app name and scheme are swapped, the play verb is not', () {
    expect(forkLecternText('Open in Absorb'), 'Open in Lectern');
    expect(
      forkLecternText("location.href='absorb://tv?h='"),
      "location.href='lectern://tv?h='",
    );
    expect(forkLecternText('Absorbing and Absorbed'), 'Absorbing and Absorbed');
    expect(forkLecternText('Absorb TV'), 'Lectern TV');
  });

  test('the wordmark and server tag name Lectern, not the Absorb pun', () {
    expect(forkAppWordmark, 'L E C T E R N');
    expect(forkServerKindTag(true), 'BookOrbit');
    expect(forkServerKindTag(false), 'ABS');
  });

  test('Lectern makes lectern:// links and reads old setup links', () {
    expect(
      SetupLinkService.isSetupLink(Uri.parse('lectern://setup/x')),
      isTrue,
    );
    // Setup links made before the rename still paste in; new ones are
    // lectern://.
    expect(
      SetupLinkService.isSetupLink(Uri.parse('absorb://setup/x')),
      isTrue,
    );
    expect(SetupLinkService.scheme, 'lectern');
    expect(TvPairLink.isTvLink(Uri.parse('lectern://tv?h=a&k=b')), isTrue);
    expect(TvPairLink.isTvLink(Uri.parse('absorb://tv?h=a&k=b')), isFalse);
    expect(sharedTextFromAppLink(Uri.parse('absorb://book?link=x')), isNull);
    expect(sharedTextFromAppLink(Uri.parse('lectern://book?link=x')), 'x');
  });

  test('sign-in returns to lectern://oauth', () {
    expect(OidcService.redirectUri, 'lectern://oauth');
  });

  test('sessions from Lectern still get the app icon', () {
    expect(absorbClientOf('Lectern'), AbsorbClient.phone);
    expect(absorbClientOf('Lectern TV'), AbsorbClient.tv);
    expect(absorbClientOf('Absorb Wear'), AbsorbClient.watch);
    expect(absorbClientOf('Web'), isNull);
  });
}
