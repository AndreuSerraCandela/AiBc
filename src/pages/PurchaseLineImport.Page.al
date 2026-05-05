page 50119 "Purchase Line Import"
{
    PageType = List;
    ApplicationArea = All;
    Caption = 'Importar líneas desde presupuesto PDF';
    SourceTable = "Purchase Line";
    SourceTableTemporary = true;
    InsertAllowed = false;
    DeleteAllowed = true;
    ModifyAllowed = true;

    layout
    {
        area(Content)
        {
            repeater(Lines)
            {
                field("Line No."; Rec."Line No.")
                {
                    Editable = false;
                }
                field(Type; Rec.Type) { }
                field("No."; Rec."No.")
                {

                }
                field(Description; Rec.Description) { }
                field(Quantity; Rec.Quantity) { }
                field("Direct Unit Cost"; Rec."Direct Unit Cost") { }
                field("Line discount %"; Rec."Line discount %") { }
                field("Vendor Item No."; Rec."Vendor Item No.") { }
            }
        }
    }

    actions
    {
        area(Processing)
        {
            action(ImportPdfLlm)
            {
                ApplicationArea = All;
                Caption = 'Importar PDF (LLM)';
                Image = Import;
                ToolTip = 'Selecciona un PDF, lo envía a UtilesIA con el histórico de facturas del proveedor (según configuración) y rellena líneas; tipo/nº vacíos se completan desde el último pedido.';

                trigger OnAction()
                begin
                    ImportPdfLlmFromUser();
                end;
            }
            action(ApplyVendorDefaults)
            {
                ApplicationArea = All;
                Caption = 'Rellenar desde último pedido';
                Image = RefreshLines;
                ToolTip = 'Asigna tipo y nº de producto/cuenta/recurso rotando las líneas del último pedido de este proveedor.';

                trigger OnAction()
                begin
                    ApplyVendorDefaultsIfVendor();
                    CurrPage.Update(false);
                end;
            }
            action(ApplyToOrder)
            {
                ApplicationArea = All;
                Caption = 'Aplicar líneas al pedido';
                Image = PostOrder;
                ToolTip = 'Inserta las líneas en el pedido de compra actual.';

                trigger OnAction()
                begin
                    ApplyLinesToPurchaseOrder();
                end;
            }
            // action(OpenSetup)
            // {
            //     ApplicationArea = All;
            //     Caption = 'Configuración LLM (Empresa)';
            //     Image = Setup;
            //     RunObject = page "Company Information";
            // }
        }
    }

    var
        PurchHeader: Record "Purchase Header";
        VendorLoaded: Boolean;

    trigger OnOpenPage()
    begin
        // Al abrir desde el pedido (RunModal + SetPurchHeader), ofrecemos de inmediato el PDF sin un segundo clic.
        if PurchHeader."No." <> '' then
            ImportPdfLlmFromUser();
    end;

    local procedure ImportPdfLlmFromUser()
    var
        CompanyInfo: Record "Company Information";
        LLM: Codeunit "LLM Import Management";
        InStr: InStream;
        FileName: Text;
        B64: Text;
        Resp: Text;
        HistLines: JsonArray;
        PurchaseLine: Record "Purchase Line";
        Charge: Record "Item Charge";
        Item: Record Item;
        GlAccount: Record "G/L Account";
        Resource: Record Resource;
        FixedAsset: Record "Fixed Asset";
        Vendor: Record Vendor;
    begin
        ClearVendorContext();
        if not PdfUploadIntoStream(FileName, InStr) then
            exit;

        LLM.GetCompanyInformationForLLM(CompanyInfo);
        CompanyInfo.TestField("UtilesIA Service URL");

        if not LLM.PreparePdfBase64ForUtilesIA(InStr, CompanyInfo, B64) then
            Error('No se pudo codificar el PDF (vacío o error interno).');

        LLM.BuildPurchaseHistoryJsonLines(PurchHeader."Buy-from Vendor No.", CompanyInfo."LLM Purch. History Max Lines", HistLines);

        if not LLM.CallUtilesIAProcess(B64, HistLines, CompanyInfo, Resp) then
            Error('Error desde UtilesIA: %1', Resp);

        if not LLM.ParseLinesFromAssistantJson(Resp, Rec, PurchHeader."No.") then
            Error('No se pudo interpretar la respuesta del LLM como JSON. Respuesta (recorte): %1', CopyStr(Resp, 1, 500));

        ApplyVendorDefaultsIfVendor();
        Vendor.Get(PurchHeader."Buy-from Vendor No.");
        Commit();
        if not Rec.FindSet() then
            exit;
        repeat
            case Rec.Type of
                Rec.Type::"G/L Account":
                    if not GlAccount.Get(Rec."No.") then begin
                        Rec.Type := Rec.Type::"G/L Account";
                        PurchaseLine.SetRange("Buy-from Vendor No.", PurchHeader."Buy-from Vendor No.");
                        PurchaseLine.SetRange("Type", PurchaseLine."Type"::"G/L Account");
                        If PurchaseLine.FindLast() Then Rec."No." := PurchaseLine."No." else Rec."No." := Vendor."Import Def. G/L Acc. No.";
                    end;
                Rec.Type::Resource:
                    if not Resource.Get(Rec."No.") then begin
                        Rec.Type := Rec.Type::"G/L Account";
                        PurchaseLine.SetRange("Buy-from Vendor No.", PurchHeader."Buy-from Vendor No.");
                        PurchaseLine.SetRange("Type", PurchaseLine."Type"::"G/L Account");
                        If PurchaseLine.FindLast() Then Rec."No." := PurchaseLine."No." else Rec."No." := Vendor."Import Def. G/L Acc. No.";
                    end;
                Rec.Type::"Fixed Asset":
                    if not FixedAsset.Get(Rec."No.") then begin
                        Rec.Type := Rec.Type::"G/L Account";
                        PurchaseLine.SetRange("Buy-from Vendor No.", PurchHeader."Buy-from Vendor No.");
                        PurchaseLine.SetRange("Type", PurchaseLine."Type"::"G/L Account");
                        If PurchaseLine.FindLast() Then Rec."No." := PurchaseLine."No." else Rec."No." := Vendor."Import Def. G/L Acc. No.";
                    end;
                Rec.Type::"Charge (Item)":
                    if not Charge.Get(Rec."No.") then begin
                        Rec.Type := Rec.Type::"G/L Account";
                        PurchaseLine.SetRange("Buy-from Vendor No.", PurchHeader."Buy-from Vendor No.");
                        PurchaseLine.SetRange("Type", PurchaseLine."Type"::"G/L Account");
                        If PurchaseLine.FindLast() Then Rec."No." := PurchaseLine."No." else Rec."No." := Vendor."Import Def. G/L Acc. No.";
                    end;
                Rec.Type::Item:
                    if not Item.Get(Rec."No.") then begin
                        Rec.Type := Rec.Type::"G/L Account";
                        PurchaseLine.SetRange("Buy-from Vendor No.", PurchHeader."Buy-from Vendor No.");
                        PurchaseLine.SetRange("Type", PurchaseLine."Type"::"G/L Account");
                        If PurchaseLine.FindLast() Then Rec."No." := PurchaseLine."No." else Rec."No." := Vendor."Import Def. G/L Acc. No.";
                    end;

            end;
            Case Vendor."Import Net Behavior" of
                Vendor."Import Net Behavior"::Amount:
                    begin
                        //Quitar tambien el dto
                        If Rec.Quantity <> 0 then
                            Rec."Direct Unit Cost" := (Rec."Direct Unit Cost" / (1 - Rec."Line discount %" / 100)) / Rec.Quantity;
                    end;
                Vendor."Import Net Behavior"::"Price and Discount":
                    begin
                        If Rec.Quantity <> 0 then
                            Rec."Line Discount %" := 0;
                    end;
            End;
            Rec.Modify();
        until Rec.Next() = 0;

        CurrPage.Update(false);
        Message('Se cargaron líneas desde el LLM. Revise tipo y producto/cuenta antes de aplicar al pedido.');
    end;

    local procedure PdfUploadIntoStream(var FileName: Text; var InStr: InStream): Boolean
    begin
        exit(UploadIntoStream('Seleccionar presupuesto PDF', '', 'PDF (*.pdf)|*.pdf', FileName, InStr));
    end;

    procedure SetPurchHeader(var NewPurchHeader: Record "Purchase Header")
    begin
        PurchHeader := NewPurchHeader;
        VendorLoaded := PurchHeader."Buy-from Vendor No." <> '';
    end;

    local procedure ClearVendorContext()
    begin
        Rec.Reset();
        Rec.DeleteAll();
    end;

    local procedure ApplyVendorDefaultsIfVendor()
    var
        LLM: Codeunit "LLM Import Management";
    begin
        if not VendorLoaded then
            exit;
        if Rec.IsEmpty then
            exit;
        LLM.ApplyDefaultsFromLastVendorOrder(PurchHeader."Buy-from Vendor No.", Rec, PurchHeader."No.");
    end;

    local procedure ApplyLinesToPurchaseOrder()
    var
        LLM: Codeunit "LLM Import Management";
        Ph: Record "Purchase Header";
    begin
        if Rec.IsEmpty then begin
            Message('No hay líneas para aplicar.');
            exit;
        end;
        if not Ph.Get(PurchHeader."Document Type", PurchHeader."No.") then
            Error('No se encontró el pedido de compra.');
        LLM.TransferBufferToPurchaseLines(Ph, Rec);
        Message('Líneas transferidas al pedido %1.', Ph."No.");
        Rec.DeleteAll();
        CurrPage.Update(false);
    end;

    trigger OnQueryClosePage(CloseAction: Action): Boolean
    begin
        if CloseAction in [Action::OK, Action::LookupOK] then
            if not Rec.IsEmpty then
                if Confirm('¿Transferir las líneas del buffer al pedido %1 antes de cerrar?', true, PurchHeader."No.") then
                    ApplyLinesToPurchaseOrder();
        exit(true);
    end;
}
