import unittest
from tool.import_catalog import mm


class DimensionsTests(unittest.TestCase):
    def test_retailer_units_preserve_real_scale(self):
        self.assertEqual(mm('5 \' 7 "'), 1702)
        self.assertEqual(mm('71 5/8 "'), 1819)
        self.assertEqual(mm('121 cm (47 5/8 ")'), 1210)
        self.assertEqual(mm('15 mm (½ ")'), 15)
        self.assertIsNone(mm(None))
        self.assertIsNone(mm('unknown'))


if __name__ == '__main__': unittest.main()
