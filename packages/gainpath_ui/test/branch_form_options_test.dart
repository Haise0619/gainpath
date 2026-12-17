import 'package:flutter_test/flutter_test.dart';
import 'package:gainpath_ui/src/shared/widgets/branch_form_options.dart';
void main() {
  test('address retains a state mentioned only in a street name', () {
    expect(BranchFormOptions.fullAddress({'address':'12 Jalan Perak', 'state':'Perak', 'country':'Malaysia'}), '12 Jalan Perak, Perak, Malaysia');
  });
  test('legacy full address does not repeat identical components', () {
    expect(BranchFormOptions.fullAddress({'address':'12 Road, Ipoh, Perak, Malaysia', 'city':'Ipoh', 'state':'Perak', 'country':'Malaysia'}), '12 Road, Ipoh, Perak, Malaysia');
  });
}
