import unittest
from evaluate import evaluate, QUERIES


class EvaluationTest(unittest.TestCase):
    def test_known_ranking(self):
        labels = iter(QUERIES)

        def describe(image):
            return dict(title=next(labels), caption='', tags=[], category='')

        def encode(text):
            return [int(q == text.strip()) for q in QUERIES]

        result = evaluate(describe, encode)
        self.assertEqual(result['ranks'], [1]*9)
        self.assertEqual(result['hit_at_3'], 1)
