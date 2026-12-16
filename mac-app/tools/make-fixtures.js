// Records the bytes the Node deck's protocol module sends, so the Swift app can be tested
// against them byte for byte. Run from the repo root with an empty HOME, so no personal
// config.json changes the output:
//
//   HOME="$(mktemp -d)" node mac-app/tools/make-fixtures.js > mac-app/Tests/DeckKitTests/Fixtures/protocol.json
//
// It never opens the pad: every send goes into a list.
const P = require('../../src/protocol');

const hex = b => Buffer.from(b).toString('hex');

function recorder() {
  const sent = [];
  return { sent, send: payload => sent.push(hex(payload)) };
}

async function record(fn) {
  const deck = recorder();
  await fn(deck);
  return deck.sent;
}

// A fake JPEG body that is not a multiple of the chunk size, so the last chunk is short.
const image = Buffer.alloc(2500);
for (let i = 0; i < image.length; i++) image[i] = (i * 7 + 3) & 0xff;

(async () => {
  const out = {
    init: await record(d => P.init(d)),
    keyImage0: await record(d => P.writeKeyImage(d, 0, image)),
    keyImage14: await record(d => P.writeKeyImage(d, 14, image)),
    stripImage2: await record(d => P.writeStripImage(d, 2, image)),
    brightness37: await record(d => P.setBrightness(d, 37)),
    clearKey4: await record(d => P.clearKey(d, 4)),
    clearAll: await record(d => P.clearAll(d)),
    keepAlive: await record(d => P.keepAlive(d)),
    shutdown: await record(d => P.shutdown(d)),
    image: hex(image),
    decode: [
      '41434b00004f4b0000010100',  // key 1 down
      '41434b00004f4b0000010000',  // key 1 up
      '41434b00004f4b00000f0100',  // key 15 down
      '41434b00004f4b00001e0100',  // round 1 down
      '41434b00004f4b00001f0000',  // round 2 up
      '41434b00004f4b0000320000',  // knob left
      '41434b00004f4b0000330000',  // knob right
      '41434b00004f4b0000230100',  // knob press
      '41434b00004f4b0000ff0100',  // write ack: not a button
      '41434b00004f4b0000000000',  // nothing pressed
      '41434b00004f4b0000770100',  // unknown id
      '00000000000000000001010000', // not an ACK frame
    ].map(r => ({ report: r, events: P.decode(Buffer.from(r, 'hex')) })),
  };
  process.stdout.write(JSON.stringify(out, null, 1) + '\n');
})();
