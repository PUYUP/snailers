import 'dart:ui' show Color, Offset;

import 'motif.dart';

// What's printed on the washi of the packs, each drawn in a box of 24 × 24. A shape without a
// colour of its own takes that of the tape's ink.

const amphoraMotif = Motif([
  MotifShape('M9 2h6v3c4 2 5 5 4 8-1 4-4 5-5 8h-4c-1-3-4-4-5-8-1-3 0-6 4-8z'),
  MotifShape('M9 5C4 4 3 8 5.5 10M15 5c5-1 6 3 3.5 5', line: 1.5),
  MotifShape('M6 11h12', color: Color(0xFFFFF3D6), line: 1.7),
]);

const archMotif = Motif([
  MotifShape(
    'M3 22V11c0-1-1-2-1-3 4 0 7-2 10-6 3 4 6 6 10 6 0 1-1 2-1 3v11h-5v-9c0-3-2-4-4-5-2 1-4 2-4 5v9z',
  ),
]);

const balloonMotif = Motif([
  MotifShape('M5.5 9a6.5 7.5 0 1 0 13 0a6.5 7.5 0 1 0 -13 0z'),
  MotifShape('M10.5 18l1.5-2 1.5 2z'),
  MotifShape('M12 18c-2 2 2 3 0 6', color: Color(0xFF6A5F56), line: 1.2),
]);

const beanMotif = Motif([
  MotifShape('M6.5 12a5.5 8 0 1 0 11 0a5.5 8 0 1 0 -11 0z', turns: [35]),
  MotifShape('M12 4c-3 5 3 10 0 16', color: Color(0xFFFFFFFF), line: 1.5, flat: true, turns: [35]),
]);

const blockPrintMotif = Motif([
  MotifShape('M12 11C9.5 8 10 4 12 2c2 2 2.5 6 0 9z', turns: [0, 60, 120, 180, 240, 300]),
  MotifShape('M10.4 12a1.6 1.6 0 1 0 3.2 0a1.6 1.6 0 1 0 -3.2 0z', color: Color(0xFFFFF3D6)),
]);

const bunnyMotif = Motif([
  MotifShape('M6.8 6a2.2 5 0 1 0 4.4 0a2.2 5 0 1 0 -4.4 0z'),
  MotifShape('M12.8 6a2.2 5 0 1 0 4.4 0a2.2 5 0 1 0 -4.4 0z'),
  MotifShape('M5.5 15a6.5 6.5 0 1 0 13 0a6.5 6.5 0 1 0 -13 0z'),
  MotifShape('M8.7 14a1 1 0 1 0 2 0a1 1 0 1 0 -2 0z', color: Color(0xFF3B2B22)),
  MotifShape('M13.3 14a1 1 0 1 0 2 0a1 1 0 1 0 -2 0z', color: Color(0xFF3B2B22)),
]);

const burstMotif = Motif([
  MotifShape('M12 8V3', line: 2.2, turns: [0, 45, 90, 135, 180, 225, 270, 315]),
  MotifShape('M10.2 12a1.8 1.8 0 1 0 3.6 0a1.8 1.8 0 1 0 -3.6 0z'),
]);

const cactusMotif = Motif([
  MotifShape('M12 22V5M12 15H6.5V10M12 13h5.5V8', line: 4),
  MotifShape('M10 2.8a2 2 0 1 0 4 0a2 2 0 1 0 -4 0z', color: Color(0xFFE0527A)),
]);

const cakeMotif = Motif([
  MotifShape('M3 12h18v9H3z'),
  MotifShape('M3 14c2 3 4 3 6 0 2 3 4 3 6 0 2 3 4 3 6 0', color: Color(0xFFFFFFFF), line: 2),
  MotifShape('M12 11V7', color: Color(0xFF6FAFB8), line: 2.2),
  MotifShape('M12 1.5c2 2.5 1.5 4 0 4s-2-1.5 0-4z', color: Color(0xFFF7A823)),
]);

const candyMotif = Motif([
  MotifShape('M9 21V8a4 4 0 0 1 8 0v2', line: 4.4),
  MotifShape(
    'M7.5 18l3-2M7.5 13l3-2M9.5 5.5l2 2M15 4.5l1 2.5',
    color: Color(0xFFFFFFFF),
    line: 1.5,
  ),
]);

const cherryMotif = Motif([
  MotifShape('M3.5 17a4 4 0 1 0 8 0a4 4 0 1 0 -8 0z'),
  MotifShape('M13 15.5a4 4 0 1 0 8 0a4 4 0 1 0 -8 0z'),
  MotifShape('M7.5 13c0-5 4-8 8-9.5 0 3 1 5 1.5 8', color: Color(0xFF3F7D5B), line: 1.7),
]);

const confettiMotif = Motif([
  MotifShape('M3 4h4v4h-4z', turns: [20], around: Offset(5, 6)),
  MotifShape('M14.7 17a2.3 2.3 0 1 0 4.6 0a2.3 2.3 0 1 0 -4.6 0z'),
  MotifShape('M13 5a2 2 0 1 0 4 0a2 2 0 1 0 -4 0z', color: Color(0xFFFFF3CF)),
  MotifShape('M4 15h6v2.6h-6z', color: Color(0xFFFFF3CF), turns: [-30], around: Offset(7, 16)),
]);

const crescentMotif = Motif([
  MotifShape('M12.5 3a9 9 0 1 0 7.6 13A7.5 7.5 0 0 1 12.5 3z'),
  MotifShape('M18 5l1 2.2 2.40.2-1.8 1.60.5 2.4-2.1-1.3-2.1 1.30.5-2.4-1.8-1.6 2.4-0.2z'),
]);

const cupMotif = Motif([
  MotifShape('M4 8h13v6a5 5 0 0 1-5 5H9a5 5 0 0 1-5-5z'),
  MotifShape('M17 10h2a2 2 0 0 1 0 5h-2M8 5V2M12 5V2', line: 1.8),
]);

const diyaMotif = Motif([
  MotifShape('M2 13h20c-1 6-5 8-10 8S3 19 2 13z'),
  MotifShape('M12 2c4 5 3 9 0 9s-4-4 0-9z', color: Color(0xFFF7A823)),
]);

const dotsMotif = Motif([
  MotifShape('M3.4 6a2.6 2.6 0 1 0 5.2 0a2.6 2.6 0 1 0 -5.2 0z'),
  MotifShape('M15.4 18a2.6 2.6 0 1 0 5.2 0a2.6 2.6 0 1 0 -5.2 0z'),
]);

const eggMotif = Motif([
  MotifShape('M12 2.5c4 0 7 6 7 11a7 7 0 0 1-14 0c0-5 3-11 7-11z'),
  MotifShape('M5.5 12l2.6 2 2.6-2 2.6 2 2.6-2 2.6 2', color: Color(0xFFFFFFFF), line: 1.6),
]);

const fanMotif = Motif([
  MotifShape('M12 21L1.5 10a15 15 0 0 1 21 0z'),
  MotifShape('M12 20L6 8M12 20V6.5M12 20l6-12', color: Color(0xFFFFFFFF), line: 1.1),
]);

const fernMotif = Motif([
  MotifShape('M12 23V2M12 8L6 4M12 8l6-4M12 14l-7-4M12 14l7-4M12 20l-6-4M12 20l6-4', line: 2.2),
]);

const pennantsMotif = Motif([
  MotifShape('M0 4q12 5 24 0', line: 1.2),
  MotifShape('M4 6h7v5H4zM14 6h7v5h-7z', color: Color(0xFFC8413A)),
  MotifShape('M4 11h7v5H4zM14 11h7v5h-7z', color: Color(0xFFFFFFFF)),
  MotifShape('M4 11h7v5H4zM14 11h7v5h-7z', color: Color(0xFFE2C9C4), line: 0.6, flat: true),
]);

const flowerMotif = Motif([
  MotifShape('M8.2 6.5a3.8 3.8 0 1 0 7.6 0a3.8 3.8 0 1 0 -7.6 0z'),
  MotifShape('M13.7 10.5a3.8 3.8 0 1 0 7.6 0a3.8 3.8 0 1 0 -7.6 0z'),
  MotifShape('M11.5 17a3.8 3.8 0 1 0 7.6 0a3.8 3.8 0 1 0 -7.6 0z'),
  MotifShape('M4.9 17a3.8 3.8 0 1 0 7.6 0a3.8 3.8 0 1 0 -7.6 0z'),
  MotifShape('M2.7 10.5a3.8 3.8 0 1 0 7.6 0a3.8 3.8 0 1 0 -7.6 0z'),
  MotifShape('M9.2 12.5a2.8 2.8 0 1 0 5.6 0a2.8 2.8 0 1 0 -5.6 0z', color: Color(0xFFFFD36B)),
]);

const folkFlowerMotif = Motif([
  MotifShape('M12 9c-4 0-5-3-4-7 2 0 3 1 4 3 1-2 2-3 4-3 1 4 0 7-4 7z'),
  MotifShape('M12 9v13M12 19c-5 0-7-3-7-6 3 0 6 2 7 6 1-4 4-6 7-6 0 3-2 6-7 6', line: 1.7),
]);

const spiralMotif = Motif([MotifShape('M0 20h4v-4h4v-4h4V8h8v8h-4v-3M12 20h12', line: 2.5)]);

const ghostMotif = Motif([
  MotifShape('M5 21V10a7 7 0 0 1 14 0v11l-3-2.2L14 21l-2-2.2L10 21l-2-2.2z'),
  MotifShape('M8.4 10a1.3 1.3 0 1 0 2.6 0a1.3 1.3 0 1 0 -2.6 0z', color: Color(0xFF3B2436)),
  MotifShape('M13 10a1.3 1.3 0 1 0 2.6 0a1.3 1.3 0 1 0 -2.6 0z', color: Color(0xFF3B2436)),
]);

const ginghamMotif = Motif([
  MotifShape('M0 6h24M0 18h24M6 0v24M18 0v24', line: 6, flat: true, opacity: 0.6),
]);

const heartMotif = Motif([MotifShape('M12 18C2 11 6 5 12 9c6-4 10 2 0 9z')]);

const asanohaMotif = Motif([
  MotifShape(
    'M12 0v24M0 6l24 12M24 6L0 18M12 0L0 6v12l12 6 12-6V6zM12 0L8 10 0 6M12 0l4 10 8-4M0 18l8-4 4 10M24 18l-8-4-4 10',
    line: 1.1,
  ),
]);

const hollyMotif = Motif([
  MotifShape('M11 12C5 13 3 9 3 5c5-1 8 1 8 7zM13 12c6 1 8-3 8-7-5-1-8 1-8 7z'),
  MotifShape('M6.9 15a2.6 2.6 0 1 0 5.2 0a2.6 2.6 0 1 0 -5.2 0z', color: Color(0xFFC8413A)),
  MotifShape('M11.9 15a2.6 2.6 0 1 0 5.2 0a2.6 2.6 0 1 0 -5.2 0z', color: Color(0xFFC8413A)),
  MotifShape('M9.4 18.8a2.6 2.6 0 1 0 5.2 0a2.6 2.6 0 1 0 -5.2 0z', color: Color(0xFFC8413A)),
]);

const kawungMotif = Motif([
  MotifShape('M8.1 5.8a3.9 5.6 0 1 0 7.8 0a3.9 5.6 0 1 0 -7.8 0z', turns: [45, 135, 225, 315]),
  MotifShape('M12 3.5v4.4', color: Color(0xFF4A2A18), line: 1.2, turns: [45, 135, 225, 315]),
]);

const kerupukMotif = Motif([
  MotifShape('M4 13a8 8 0 1 0 16 0a8 8 0 1 0 -16 0z'),
  MotifShape(
    'M8 10c2-2 4 2 6 0s3 0 2 2-4 1-5 3-4 1-4-1 0-3 1-4zM12 5V0',
    color: Color(0xFFD9A24B),
    line: 1.4,
  ),
]);

const ketupatMotif = Motif([
  MotifShape('M12 2l9 9-9 9-9-9z'),
  MotifShape(
    'M7.5 6.5l9 9M16.5 6.5l-9 9M5.2 8.8l9 9M18.8 8.8l-9 9M12 20v3M10.5 20l-1.5 3M13.5 20l1.5 3',
    color: Color(0xFFF6F0C8),
    line: 1.3,
  ),
]);

const meanderMotif = Motif([MotifShape('M0 20h20V4H6v10h8V9h-3M20 20h4', line: 2.5)]);

const knitMotif = Motif([
  MotifShape('M10 2h4v4h4v4h4v4h-4v4h-4v4h-4v-4H6v-4H2v-4h4V6h4z'),
  MotifShape('M10 10h4v4h-4z', color: Color(0xFFFFF9EC)),
]);

const lampionMotif = Motif([
  MotifShape('M3.5 11a8.5 6.5 0 1 0 17 0a8.5 6.5 0 1 0 -17 0z'),
  MotifShape('M8.5 3h7v2h-7zM8.5 17h7v2h-7z'),
  MotifShape(
    'M8.5 5.5c-2 3-2 8 0 11M15.5 5.5c2 3 2 8 0 11M12 19v4',
    color: Color(0xFFE9B44C),
    line: 1.4,
  ),
]);

const lanternMotif = Motif([
  MotifShape('M8 8h8l3 5-3 6H8l-3-6z'),
  MotifShape('M9 7l3-4 3 4zM9 20h6v1.6H9z'),
  MotifShape('M9.5 9.5v8M14.5 9.5v8', color: Color(0xFFFFF3CF), line: 1.2),
]);

const leafMotif = Motif([
  MotifShape('M5 20C4 10 10 4 20 4c0 10-5 16-15 16z'),
  MotifShape('M5 20L15 9', color: Color(0xFFFFFFFF), line: 1.3, flat: true),
]);

const letterMotif = Motif([
  MotifShape(
    'M4.5 5.5h15a2 2 0 0 1 2 2v9.5a2 2 0 0 1 -2 2h-15a2 2 0 0 1 -2 -2v-9.5a2 2 0 0 1 2 -2z',
  ),
  MotifShape('M3.5 7l8.5 6.5L20.5 7', color: Color(0xFFFFFFFF), line: 1.5),
  MotifShape('M9.8 13.5a2.2 2.2 0 1 0 4.4 0a2.2 2.2 0 1 0 -4.4 0z', color: Color(0xFFC8413A)),
]);

const linesMotif = Motif([MotifShape('M0 6h24M0 18h24', line: 2.2, flat: true)]);

const lotusMotif = Motif([
  MotifShape(
    'M12 4c3 4 3 9 0 13-3-4-3-9 0-13zM4 7c4 1 6 5 7 10-5 0-8-4-7-10zM20 7c-4 1-6 5-7 10 5 0 8-4 7-10z',
  ),
  MotifShape('M5 20h14', line: 2),
]);

const airmailMotif = Motif([
  MotifShape('M-2 26L6 -2h5L3 26zM22 26L30 -2h5L27 26z', color: Color(0xFFD9574A)),
  MotifShape('M10 26L18 -2h5L15 26z'),
]);

const maizeMotif = Motif([
  MotifShape('M12 2c4 3 4 12 0 16-4-4-4-13 0-16z', color: Color(0xFFE9B44C)),
  MotifShape('M9.5 8h5M9.2 11h5.6M10 14h4', color: Color(0xFFB9791F), line: 1),
  MotifShape('M4 9c1 7 4 11 8 13-1-5-3-10-8-13zM20 9c-1 7-4 11-8 13 1-5 3-10 8-13z'),
]);

const mandalaMotif = Motif([
  MotifShape(
    'M9.7 5.5a2.3 4.3 0 1 0 4.6 0a2.3 4.3 0 1 0 -4.6 0z',
    turns: [0, 45, 90, 135, 180, 225, 270, 315],
  ),
  MotifShape('M9.4 12a2.6 2.6 0 1 0 5.2 0a2.6 2.6 0 1 0 -5.2 0z', color: Color(0xFFF7A823)),
]);

const marigoldMotif = Motif([
  MotifShape('M9 5.5a3 3 0 1 0 6 0a3 3 0 1 0 -6 0z', turns: [0, 45, 90, 135, 180, 225, 270, 315]),
  MotifShape('M7 12a5 5 0 1 0 10 0a5 5 0 1 0 -10 0z'),
  MotifShape('M9.5 12a2.5 2.5 0 1 0 5 0a2.5 2.5 0 1 0 -5 0z', color: Color(0xFFFFF3D6), line: 1.3),
]);

const megaMendungMotif = Motif([
  MotifShape('M2 18c0-4 3-5 5-4 0-5 6-6 8-2 4-1 7 2 6 6', line: 1.9),
  MotifShape('M6 18.5c0.5-1.5 2-1.7 3-1 0.5-2.7 3.6-3 4.6-0.6 1.9-0.4 3.30.4 3.4 1.6', line: 1.9),
]);

const melatiMotif = Motif([
  MotifShape('M9 6.5a3 4.6 0 1 0 6 0a3 4.6 0 1 0 -6 0z', turns: [0, 72, 144, 216, 288]),
  MotifShape('M9.7 12a2.3 2.3 0 1 0 4.6 0a2.3 2.3 0 1 0 -4.6 0z', color: Color(0xFFE9B44C)),
]);

const moonMotif = Motif([
  MotifShape('M15 3a9 9 0 1 0 6 14A8 8 0 0 1 15 3z'),
  MotifShape('M18.6 7a1.4 1.4 0 1 0 2.8 0a1.4 1.4 0 1 0 -2.8 0z'),
]);

const oliveMotif = Motif([
  MotifShape('M3 21C9 17 15 11 20 3', line: 1.5),
  MotifShape('M1 14a4 1.9 0 1 0 8 0a4 1.9 0 1 0 -8 0z', turns: [60], around: Offset(5, 14)),
  MotifShape('M6 9a4 1.9 0 1 0 8 0a4 1.9 0 1 0 -8 0z', turns: [65], around: Offset(10, 9)),
  MotifShape('M10.5 4.5a4 1.9 0 1 0 8 0a4 1.9 0 1 0 -8 0z', turns: [70], around: Offset(14.5, 4.5)),
  MotifShape('M7 18.5a4 1.9 0 1 0 8 0a4 1.9 0 1 0 -8 0z', turns: [-5], around: Offset(11, 18.5)),
  MotifShape('M12 13.5a4 1.9 0 1 0 8 0a4 1.9 0 1 0 -8 0z', turns: [-5], around: Offset(16, 13.5)),
  MotifShape('M16.5 8a4 1.9 0 1 0 8 0a4 1.9 0 1 0 -8 0z', turns: [-5], around: Offset(20.5, 8)),
  MotifShape('M7.5 14.5a2 2 0 1 0 4 0a2 2 0 1 0 -4 0z', color: Color(0xFF5B5A3A)),
]);

const paisleyMotif = Motif([
  MotifShape('M14 2c1 4 7 7 5 13-1.5 4.5-6 7-10 5-4.5-2-5-8-1-10 3-1.5 5-3 6-8z'),
  MotifShape('M8.5 14.5a3 3 0 1 0 6 0a3 3 0 1 0 -6 0z', color: Color(0xFFFFF3D6), line: 1.5),
]);

const papyrusMotif = Motif([
  MotifShape('M12 23V11M12 11L4 4M12 11L8 2.5M12 11l0-9M12 11l4-8.5M12 11l8-7', line: 1.9),
]);

const parangMotif = Motif([
  MotifShape(
    'M-4 24C4 22 2 14 10 12S20 2 28 0M-16 24c8-2 6-10 14-12S8 2 16 0M8 24c8-2 6-10 14-12',
    line: 4,
  ),
  MotifShape('M1.4 4a1.6 1.6 0 1 0 3.2 0a1.6 1.6 0 1 0 -3.2 0z'),
  MotifShape('M13.4 20a1.6 1.6 0 1 0 3.2 0a1.6 1.6 0 1 0 -3.2 0z'),
]);

const petalMotif = Motif([
  MotifShape('M5 9c0-4 4-6 7-6 0 4-3 7-7 6zM14 20c-1-3 1-6 5-7 1 4-2 7-5 7z'),
]);

const papelPicadoMotif = Motif([
  MotifShape('M0 3h24', line: 1.3),
  MotifShape(
    'M3 3h18v14l-3 4-3-4-3 4-3-4-3 4-3-4zM12 6l2 3-2 3-2-3zM6.5 7a1.7 1.7 0 1 0 0.1 0zM17.5 7a1.7 1.7 0 1 0 0.1 0zM7 13h3v2H7zM14 13h3v2h-3z',
    evenOdd: true,
  ),
]);

const pinMotif = Motif([
  MotifShape('M12 22C5 14 5 11 5 9a7 7 0 0 1 14 0c0 2 0 5-7 13z'),
  MotifShape('M9.4 9a2.6 2.6 0 1 0 5.2 0a2.6 2.6 0 1 0 -5.2 0z', color: Color(0xFFFFFFFF)),
]);

const planeMotif = Motif([
  MotifShape('M2 12L22 3l-5 18-5-7z'),
  MotifShape('M12 14L22 3', color: Color(0xFFFFFFFF), line: 1.2, flat: true),
]);

const pumpkinMotif = Motif([
  MotifShape('M2.5 14a5.5 6.5 0 1 0 11 0a5.5 6.5 0 1 0 -11 0z'),
  MotifShape('M10.5 14a5.5 6.5 0 1 0 11 0a5.5 6.5 0 1 0 -11 0z'),
  MotifShape('M7.5 14a4.5 7 0 1 0 9 0a4.5 7 0 1 0 -9 0z'),
  MotifShape('M12 7c0-2 1-3 3-4', color: Color(0xFF3F7D5B), line: 2.2),
  MotifShape('M7 11l3 3H6zM17 11l1 3h-4zM7 16.5h10c-1 3-9 3-10 0z', color: Color(0xFF3B2436)),
]);

const pyramidMotif = Motif([
  MotifShape('M1 20L10 5l9 15z'),
  MotifShape('M14 20l5-8 5 8z'),
  MotifShape('M10 5l3.5 15', color: Color(0xFFFFF3D6), line: 1.3),
  MotifShape('M16.7 5.5a2.3 2.3 0 1 0 4.6 0a2.3 2.3 0 1 0 -4.6 0z', color: Color(0xFFE58A3C)),
]);

const sakuraMotif = Motif([
  MotifShape(
    'M12 12C8 8 8.5 4 11 2.5l1 1.5 1-1.5C15.5 4 16 8 12 12z',
    turns: [0, 72, 144, 216, 288],
  ),
  MotifShape('M10.3 12a1.7 1.7 0 1 0 3.4 0a1.7 1.7 0 1 0 -3.4 0z', color: Color(0xFFC9506F)),
]);

const snowflakeMotif = Motif([
  MotifShape(
    'M12 3v18M4.2 7.5l15.6 9M19.8 7.5l-15.6 9M12 6l-2-2M12 6l2-2M12 18l-2 2M12 18l2 2',
    line: 1.9,
  ),
]);

const starMotif = Motif([
  MotifShape('M12 3l2.6 5.9 6.40.6-4.8 4.2 1.4 6.3L12 16.7 6.4 20l1.4-6.3L3 9.5l6.4-0.6z'),
]);

const stepPyramidMotif = Motif([
  MotifShape('M2 21v-4h3v-4h3V9h2V5h4v4h2v4h3v4h3v4z'),
  MotifShape('M12 9v12', color: Color(0xFFFFF3D6), line: 2),
]);

const stripesMotif = Motif([
  MotifShape('M-2 26L10 -2M10 26L22 -2M22 26L34 -2', line: 4, flat: true),
]);

const treeMotif = Motif([MotifShape('M12 2l5 7h-3l5 7h-6v5h-2v-5H5l5-7H7z')]);

const tulipMotif = Motif([
  MotifShape('M6 4l3 2.5L12 3l3 3.5L18 4c1 6-1 9.5-6 9.5S5 10 6 4z'),
  MotifShape(
    'M12 13.5V22M12 20c-3 0-4-2-4.5-4M12 20c3 0 4-2 4.5-4',
    color: Color(0xFF3F7D5B),
    line: 1.8,
  ),
]);

const seigaihaMotif = Motif([
  MotifShape(
    'M0 12a12 12 0 0 1 24 0M4 12a8 8 0 0 1 16 0M8 12a4 4 0 0 1 8 0M-12 24a12 12 0 0 1 24 0M-8 24a8 8 0 0 1 16 0M-4 24a4 4 0 0 1 8 0M12 24a12 12 0 0 1 24 0M16 24a8 8 0 0 1 16 0',
    line: 1.7,
  ),
]);

const zelligeMotif = Motif([
  MotifShape(
    'M12 1l3.2 4.3L20 4.5l-0.8 4.8L23.5 12l-4.3 2.70.8 4.8-4.8-0.8L12 23l-3.2-4.3-4.80.80.8-4.8L0.5 12l4.3-2.7L4 4.5l4.80.8z',
  ),
  MotifShape('M12 8l4 4-4 4-4-4z', color: Color(0xFFFFF3D6)),
]);

const zigzagMotif = Motif([
  MotifShape('M0 9l6-5 6 5 6-5 6 5M0 20l6-5 6 5 6-5 6 5', line: 2.6, flat: true),
]);
