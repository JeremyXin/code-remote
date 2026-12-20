import qrcode from 'qrcode-terminal';

export function printQr(text: string): void {
  qrcode.generate(text, { small: true }, (qr: string) => {
    process.stdout.write(`${qr}\n`);
  });
}
