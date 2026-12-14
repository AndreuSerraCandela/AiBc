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

    actions
    {
        addlast(Processing)
        {
            action(SyncUtilesIARagHistory)
            {
                ApplicationArea = All;
                Caption = 'Sincronizar histórico UtilesIA';
                Image = Export;
                ToolTip = 'Envía a UtilesIA las últimas líneas registradas de compra de este proveedor para alimentar el RAG SQL local.';

                trigger OnAction()
                var
                    HistorySync: Codeunit "LLM Import Management";
                    Synced: Integer;
                begin
                    Synced := HistorySync.SyncVendorPurchaseHistory(Rec."No.");
                    Message('Líneas enviadas a UtilesIA: %1.', Synced);
                end;
            }
        }
    }
}
