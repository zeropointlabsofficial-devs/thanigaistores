export const productUnits = [
  'kg',
  'g',
  'litre',
  'ml',
  'piece',
  'packet',
  'boxes',
  'box',
  'bottle',
  'pai',
  'Can',
  'Bundle',
  'saram',
  'Bag',
] as const;

export type ProductUnit = (typeof productUnits)[number];

export interface SellingUnitConfig {
  name: string;
  packSize: string;
  price?: string;
  quantityIncrement?: string;
}

export interface Product {
  id: string;
  name: string;
  sku: string | null;
  category: string;
  unit: ProductUnit;
  purchasePrice: string;
  sellingPrice: string;
  mrp?: string | null;
  sellingQuantity: string;
  quantityIncrement: string | null;
  sellingUnits: SellingUnitConfig[];
  openingStockQuantity?: string;
  stockQuantity?: string;
  hsnCode?: string;
  gstRate: string;
  createdAt: string;
  updatedAt: string;
}

export interface ProductInput {
  name: string;
  sku: string | null;
  category: string;
  unit: ProductUnit;
  purchasePrice: string;
  sellingPrice: string;
  mrp?: string | null;
  sellingQuantity: string;
  quantityIncrement?: string | null;
  sellingUnits?: SellingUnitConfig[];
  openingStockQuantity?: string;
  hsnCode?: string;
  gstRate: string;
}

export interface ProductRepository {
  list(search: string): Promise<Product[]>;
  findById(id: string): Promise<Product | null>;
  create(input: ProductInput, actorId?: string): Promise<Product>;
  update(id: string, input: ProductInput, actorId?: string): Promise<Product | null>;
  softDelete(id: string, actorId?: string): Promise<boolean>;
}
