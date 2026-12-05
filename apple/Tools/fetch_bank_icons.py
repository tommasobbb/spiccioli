"""Download the banks' app icons from the App Store into App/Assets.xcassets/BankIcons.

The app shows a connected bank with its app icon (BankMark). Icons are bundled, so the app never
fetches them: it works offline and tells nobody which banks I use. To add a bank: add its key and
App Store bundle id here, run `make bank-icons`, then teach `BankIcon` (SpiccioliCore) its name.
Only the Python standard library: `python3 apple/Tools/fetch_bank_icons.py`.
"""

import json
import pathlib
import urllib.parse
import urllib.request

# Asset key -> bundle id of the bank's own app on the Italian App Store.
APPS = {
    "bbva": "com.bbva.italy",
    "bnl": "it.bnl.apps.banking",
    "bper": "it.bper.mobilebanking",
    "banco-bpm": "it.bancopopolare.youapp.produzione",
    "banca-generali": "it.bancagenerali.bgmobile",
    "credit-agricole": "it.caitalia.apphub",
    "deutsche-bank": "com.db.pbc.miabanca",
    "fineco": "com.fineco.fineco",
    "illimity": "com.illimity.mobile.rtl",
    "ing": "it.ing.app.OneApp",
    "intesa-sanpaolo": "com.intesasanpaolo.ibiphone",
    "isybank": "com.intesasanpaolo.isybank.mobile",
    "mediolanum": "it.bancamediolanum.imedfullclient",
    "mps": "com.mps.mb",
    "n26": "de.no26.Number26",
    "paypal": "com.yourcompany.PPClient",
    "poste": "it.poste.spim",
    "revolut": "com.revolut.revolut",
    "sella": "22J88L6NGX.banca.sella.it",
    "trade-republic": "de.traderepublic.app",
    "unicredit": "com.internet.unicredit.iphoneapp",
    "wise": "com.transferwise.Transferwise",
}
SIZE_PT = 44  # BankMark's side
SCALES = (2, 3)
CATALOG = pathlib.Path(__file__).resolve().parents[1] / "App/Assets.xcassets/BankIcons"


def artwork_url(bundle_id: str) -> str:
    query = urllib.parse.urlencode({"bundleId": bundle_id, "country": "it"})
    with urllib.request.urlopen(f"https://itunes.apple.com/lookup?{query}") as response:
        results = json.load(response)["results"]
    if not results:
        raise SystemExit(f"no App Store app with bundle id {bundle_id}")
    return str(results[0]["artworkUrl512"])


def sized(url: str, pixels: int) -> str:
    """The App Store serves any size: the last path part is like `512x512bb.jpg`."""
    return url.rsplit("/", 1)[0] + f"/{pixels}x{pixels}bb.png"


def write_imageset(key: str, url: str) -> None:
    folder = CATALOG / f"bank-{key}.imageset"
    folder.mkdir(parents=True, exist_ok=True)
    images = []
    for scale in SCALES:
        name = f"{key}@{scale}x.png"
        with urllib.request.urlopen(sized(url, SIZE_PT * scale)) as response:
            (folder / name).write_bytes(response.read())
        images.append({"filename": name, "idiom": "universal", "scale": f"{scale}x"})
    contents = {"images": images, "info": {"author": "xcode", "version": 1}}
    (folder / "Contents.json").write_text(json.dumps(contents, indent=2) + "\n")


def main() -> None:
    CATALOG.mkdir(parents=True, exist_ok=True)
    namespace = {"info": {"author": "xcode", "version": 1}}
    (CATALOG / "Contents.json").write_text(json.dumps(namespace, indent=2) + "\n")
    for key, bundle_id in sorted(APPS.items()):
        write_imageset(key, artwork_url(bundle_id))
        print(f"bank-{key}")


if __name__ == "__main__":
    main()
