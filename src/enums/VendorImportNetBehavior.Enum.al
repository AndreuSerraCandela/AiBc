enum 50106 "Vendor Import Net Behavior"
{
    Extensible = true;
    Caption = 'Comportamiento neto importación';

    value(0; Price)
    {
        Caption = 'Neto = Precio';
    }
    value(1; "Price and Discount")
    {
        Caption = 'Neto = Precio + Descuento';
    }
    value(2; Amount)
    {
        Caption = 'Neto = Importe';
    }
}
