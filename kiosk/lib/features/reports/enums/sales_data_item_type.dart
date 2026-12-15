enum SalesDataItemType {
  productGroup('Product Group'),
  product('Product'),
  productVariant('Product Variant'),
  user('User'),
  payment('Payment Method');

  const SalesDataItemType(this.title);

  final String title;
}
