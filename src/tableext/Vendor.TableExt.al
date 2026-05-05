tableextension 50107 "Vendor Import Defaults" extends Vendor
{
    fields
    {
        field(95120; "Import Def. G/L Acc. No."; Code[20])
        {
            Caption = 'Cuenta contable por defecto (import.)';
            DataClassification = CustomerContent;
            TableRelation = "G/L Account" where("Account Type" = const(Posting), Blocked = const(false));
            ToolTip = 'Cuenta de mayor sugerida al importar líneas (p. ej. desde presupuesto PDF) cuando no se identifica producto.';
        }
        field(95121; "Import Net Behavior"; Enum "Vendor Import Net Behavior")
        {
            Caption = 'Comportamiento neto';
            DataClassification = CustomerContent;
            InitValue = Price;
            ToolTip = 'Define cómo interpretar el neto del proveedor respecto al precio unitario, descuento e importe de línea.';
        }
    }
}
