pageextension 50108 "Vendor Card Import Defaults" extends "Vendor Card"
{
    layout
    {
        addlast(General)
        {
            group(ImportPurchaseDefaults)
            {
                Caption = 'Importación compra';
                field("Import Def. G/L Acc. No."; Rec."Import Def. G/L Acc. No.")
                {
                    ApplicationArea = All;
                    ToolTip = 'Cuenta de mayor por defecto para líneas importadas sin producto.';
                }
                field("Import Net Behavior"; Rec."Import Net Behavior")
                {
                    ApplicationArea = All;
                }
            }
        }
    }
}
