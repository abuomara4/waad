// one continuous narration in the owner's own voice (cloned with his consent on Sawtak, 2026-12-08; public/vo5/full.wav (مُسَيَّر with diacritics, owner's correction)),
// recorded in one request so the tone stays the same. START[i] = second where sentence i begins: the long pauses
// between paragraphs found in the audio, and inside the long middle stretch, the pause nearest each sentence's share
// of the characters (steady pace). FULL = length of the file.
export const START = [0, 4.23, 12.13, 25.97, 31.77, 37.5, 41.89, 47.17, 51.11, 57.1] as const;
// 2026-12-27: the sentence about the law and accounting offices was recorded on its own in the same voice (vo6/offices.wav, 5.44 s) and
// laid into the pause before the offer: the long take plays up to CUT, then the new sentence, then the take goes on SHIFT seconds later.
export const CUT = 50.8, SHIFT = 6.19, OFFICES = 51.11, OFFICES_LEN = 5.44;
// 2026-12-28: the offer's sentence is new (request a demo, no trial), recorded on its own in the same voice (vo7/offer.wav): the old take stops at CUT
export const OFFER = 57.1, OFFER_LEN = 4.48;
export const FULL = OFFER + OFFER_LEN;
