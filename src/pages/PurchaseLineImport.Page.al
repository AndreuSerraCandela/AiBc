page 50119 "Purchase Line Import"
{
    PageType = List;
    ApplicationArea = All;
    Caption = 'Importar líneas PDF';
    SourceTable = "Purchase Line";
    SourceTableTemporary = true;
    InsertAllowed = false;
    DeleteAllowed = false;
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
            action(DeleteLines)
            {
                ApplicationArea = All;
                Caption = 'Borrar lineas';
                Image = Delete;
                ToolTip = 'Elimina la lineaa seleccionadas.';
                Scope = Repeater;

                trigger OnAction()

                begin
                    CurrPage.SetSelectionFilter(Rec);
                    if Rec.FindSet() then
                        repeat
                            Rec.Delete();
                        until Rec.Next() = 0;
                    Rec.Reset();
                    CurrPage.Update(false);
                end;
            }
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
        area(Promoted)
        {
            actionref(DeleteLinesAction; DeleteLines) { }

        }
    }

    var
        PurchHeader: Record "Purchase Header";
        VendorLoaded: Boolean;
        LinesTransferred: Boolean;

    trigger OnOpenPage()
    var
        InStr: InStream;
        FileName: Text;
        Base64EncodedString: Text;
        ControlOcr: Codeunit "Control Ocr";
        LLM: Codeunit "LLM Import Management";
        CompanyInfo: Record "Company Information";
        JsonObj: JsonObject;
        JsonArrayFields: JsonArray;
        JsonFiled: JsonObject;
        Url: Text;
        GenSetup: Record "General Ledger Setup";
        Json: Text;
        Carga: Codeunit "Control Ocr";
        ListaCif: Text;
        RequestType: Option Get,patch,put,post,delete;
        Empresa: Text;
        DocAttachment: Record "Document Attachment";
        Id: Integer;
        RecRef: RecordRef;
        EntryNo: Integer;
        IncomingDocument: Record "Incoming Document";
        Vendor: Record Vendor;
        PurChaseLine: Record "Purchase Line";
        LineasPendientesFacturar: Record "Purchase Line";
        LineasOcr: Record "Reminder Line";
        LineasAlbarand: Record "Purch. Rcpt. Line";
        GLAccountCode: Code[20];
        Base: Decimal;
        LineNo: Integer;
    begin
        Empresa := CompanyName;
        // Al abrir desde el pedido (RunModal + SetPurchHeader), ofrecemos de inmediato el PDF sin un segundo clic.
        if (PurchHeader."No." <> '') And (PurchHeader."Document Type" = PurchHeader."Document Type"::Order) then
            ImportPdfLlmFromUser();
        if (PurchHeader."No." <> '') And (PurchHeader."Document Type" = PurchHeader."Document Type"::Invoice) then begin
            if not PdfUploadIntoStream(FileName, InStr) then
                exit;
            LLM.GetCompanyInformationForLLM(CompanyInfo);
            CompanyInfo.TestField("UtilesIA Service URL");
            ListaCif := Carga.QuitarCaracter(CompanyInfo."VAT Registration No.");

            if not LLM.PreparePdfBase64ForUtilesIA(InStr, CompanyInfo, Base64EncodedString) then
                Error('No se pudo codificar el PDF (vacío o error interno).');
            //Istremam to base64
            //Base64EncodedString := TempBlob2.ToBase64(IStream);
            GenSetup.Get();
            Url := GenSetup."UrlOcr";
            // Clear(JsonObj);
            // Clear(JsonArrayFields);
            // Clear(JsonFiled);
            // JsonFiled.Add('name', 'cifsEncontrados');
            // JsonFiled.Add('description', 'Devuelve una lista, separada por comas, de todos los cif encontrados en el documento.');
            // JsonArrayFields.Add(JsonFiled);
            // Clear(JsonFiled);
            // JsonFiled.Add('name', 'cifProveedor');
            // JsonFiled.Add('description', 'Cif del proveedor sin puntos ni espacios.');
            // JsonArrayFields.Add(JsonFiled);
            // Clear(JsonFiled);
            // JsonFiled.Add('name', 'nombreProveedor');
            // JsonFiled.Add('description', 'Nombre del proveedor.');
            // JsonArrayFields.Add(JsonFiled);
            // Clear(JsonFiled);
            // JsonFiled.Add('name', 'cifCliente');
            // JsonFiled.Add('description', 'Cif o D.N.I o C.I.F , sin puntos ni espacios,  solo puede ser uno de la siguiente lista separada por comas, si no devuleve null: [' + ListaCif + ']');
            // JsonArrayFields.Add(JsonFiled);
            // // Clear(JsonFiled);
            // // JsonFiled.Add('name', 'cifEmpresa');
            // // JsonFiled.Add('description', 'Cif , sin puntos ni espacios,  solo puede ser uno de la siguiente lista separada por comas, si no devuleve null: [' + ListaCifEs + ']');
            // // JsonArrayFields.Add(JsonFiled);
            // Clear(JsonFiled);
            // JsonFiled.Add('name', 'nFactura');
            // JsonFiled.Add('description', 'Número de la factura.');
            // JsonArrayFields.Add(JsonFiled);
            // Clear(JsonFiled);
            // JsonFiled.Add('name', 'fechaFactura');
            // JsonFiled.Add('description', 'Fecha de la factura.');
            // JsonArrayFields.Add(JsonFiled);
            // Clear(JsonFiled);
            // JsonFiled.Add('name', 'pedidoProveedor');
            // JsonFiled.Add('description', 'Número de pedido en la cabecera o en las línea, si no se encuentra, devuelve null');
            // JsonArrayFields.Add(JsonFiled);
            // Clear(JsonFiled);
            // JsonFiled.Add('name', 'albaranProveedor');
            // JsonFiled.Add('description', 'Número de albarán en la cabecera o en las líneas, si no se encuentra, devuelve null');
            // JsonArrayFields.Add(JsonFiled);
            // Clear(JsonFiled);
            // JsonFiled.Add('name', 'baseImponible');
            // JsonFiled.Add('description', 'Base imponible de la factura.');
            // JsonArrayFields.Add(JsonFiled);
            // Clear(JsonFiled);
            // JsonFiled.Add('name', '%Iva');
            // JsonFiled.Add('description', 'Porcentajes de IVA de la factura. (Es un array de porcentajes de IVA que se aplican a la factura)');
            // JsonArrayFields.Add(JsonFiled);
            // Clear(JsonFiled);
            // JsonFiled.Add('name', 'cuotaIva');
            // JsonFiled.Add('description', 'Cuota de IVA de la factura. El valor total del IVA');
            // JsonArrayFields.Add(JsonFiled);
            // Clear(JsonFiled);
            // JsonFiled.Add('name', 'total');
            // JsonFiled.Add('description', 'Total de la factura.');
            // JsonArrayFields.Add(JsonFiled);
            // Clear(JsonFiled);

            // JsonObj.Add('fields', JsonArrayFields);
            // JsonObj.Add('invoiceType', 'invoice_buys');
            // JsonObj.Add('base64', Base64EncodedString);
            // JsonObj.WriteTo(Json);
            clear(json);
            Clear(JsonObj);
            JsonObj.Add('base64', Base64EncodedString);
            JsonObj.WriteTo(Json);
            Clear(Carga);
            Json := carga.RestApi(Url + '-azure', RequestType::Post, Json);
            //Json := carga.RestApi(Url, RequestType::Post, Json);
            //{"message":"OCR procesado correctamente","data":{"data":{"fields":{"cifsEncontrados":"","cifProveedor":"","nombreProveedor":"","cifCliente":null,"nFactura":"","fechaFactura":"","pedidoProveedor":null,"albaranProveedor":null,"baseImponible":"","%Iva":"","cuotaIva":"","total":""},"lines":[]}}}
            // if IsOcrVendorDataBlankorNull(Json) then
            //   Json := '{"message":"OCR no procesado"}';

            DocAttachment.SetRange("Table ID", Database::"Purchase Header");
            DocAttachment.SetRange("Document Type", DocAttachment."Document Type"::Invoice);
            DocAttachment.SetRange("No.", PurchHeader."No.");
            DocAttachment.SetRange("File Name", PurchHeader."No.");
            if DocAttachment.FindLast() then
                Id := DocAttachment.ID else begin
                DocAttachment.SetRange("File Name");
                if DocAttachment.FindLast() then
                    Id := DocAttachment.ID + 1
                else
                    Id := 1;

                DocAttachment.Init();
                DocAttachment.ID := Id;
                DocAttachment."Table ID" := Database::"Purchase Header";
                DocAttachment."No." := PurchHeader."No.";
                DocAttachment."Document Type" := DocAttachment."Document Type"::Invoice;
                DocAttachment."File Name" := PurchHeader."No.";
                DocAttachment."File Type" := "Document Attachment File Type"::pdf;
                DocAttachment."File Extension" := 'pdf';
                RecRef.GetTable(PurchHeader);
                DocAttachment.Url := DocAttachment.FormBase64ToUrl(Base64EncodedString, DocAttachment."File Name", DocAttachment.ID_Url);
                DocAttachment.Insert();
                Commit();
            end;
            DocAttachment.Get(Database::"Purchase Header", PurchHeader."No.", DocAttachment."Document Type"::Invoice, 0, Id);
            If Not Carga.CargaDeFacturas(Json, Empresa, Base64EncodedString, DocAttachment.Url, EntryNo) Then begin
                // clear(json);
                // Clear(JsonObj);
                // JsonObj.Add('base64', Base64EncodedString);
                // JsonObj.WriteTo(Json);
                // Clear(Carga);
                // Json := carga.RestApi(Url + '-azure', RequestType::Post, Json);
                //If Not Carga.CargaDeFacturas(Json, Empresa, Base64EncodedString, DocAttachment.Url, EntryNo) Then
                Error('No se pudo cargar las facturas desde el LLM de Azure.');
            end;
            Commit();
            If IncomingDocument.get(EntryNo) then begin
                IncomingDocument."Document Type" := IncomingDocument."Document Type"::"Purchase Invoice";
                IncomingDocument."Document No." := PurchHeader."No.";
                IncomingDocument."Vendor No." := PurchHeader."Buy-from Vendor No.";
                IncomingDocument."Vendor VAT Registration No." := PurchHeader."VAT Registration No.";
                IncomingDocument.Modify();
                Carga.CreatePurchHeader(IncomingDocument);
                Commit();
                PurChaseLine.SetRange("Document Type", PurchHeader."Document Type");
                PurChaseLine.SetRange("Document No.", PurchHeader."No.");
                if Not PurChaseLine.FindSet() then begin
                    CalculaCuentaHistorico(PurchHeader."Buy-from Vendor No.", GLAccountCode);
                    LineasOcr.SetRange("Reminder No.", Format(IncomingDocument."Entry No."));
                    if LineasOcr.FindSet() then
                        repeat
                            LineasPendientesFacturar.SetRange("Document Type", PurchHeader."Document Type"::Order);
                            LineasPendientesFacturar.SetRange("Buy-from Vendor No.", PurchHeader."Buy-from Vendor No.");
                            LineasPendientesFacturar.SetFilter("Qty. Rcd. Not Invoiced", '<>%1', 0);
                            If LineasOcr.Amount <> 0 Then Base := LineasOcr.Amount else Base := LineasOcr.ImporteTotal - LineasOcr.ImporteImpuesto;
                            LineasPendientesFacturar.SetRange("Line Amount", Base);
                            if LineasPendientesFacturar.FindSet() then begin
                                LineasAlbarand.SetRange("Order No.", LineasPendientesFacturar."Document No.");
                                LineasAlbarand.SetRange("Order Line No.", LineasPendientesFacturar."Line No.");
                                if LineasAlbarand.FindSet() then begin
                                    repeat
                                        LineNo += 10000;
                                        insertaLineas2(PurchHeader, LineasAlbarand, LineasOcr."Line No." * 10000 + LineNo);
                                    until LineasAlbarand.Next() = 0;
                                end;


                            end else begin
                                LineasAlbarand.Reset();
                                LineasAlbarand.SetRange("Buy-from Vendor No.", PurchHeader."Buy-from Vendor No.");
                                LineasAlbarand.SetFilter("Qty. Rcd. Not Invoiced", '<>%1', 0);
                                If LineasOcr.Amount <> 0 Then Base := LineasOcr.Amount else Base := LineasOcr.ImporteTotal - LineasOcr.ImporteImpuesto;
                                LineasAlbarand.SetRange("Amount", Base);
                                if LineasAlbarand.FindSet() then begin

                                    insertaLineas2(PurchHeader, LineasAlbarand, LineasOcr."Line No." * 10000);

                                end else begin

                                    Rec.Init();
                                    Rec.Type := Rec.type::"G/L Account";
                                    rec."Line No." := LineasOcr."Line No." * 10000;
                                    Rec."No." := GLAccountCode;
                                    If LineasOcr.Concepto <> '' then
                                        Rec.Description := CopyStr(LineasOcr.Concepto, 1, MaxStrLen(Rec.Description)) else
                                        Rec.Description := LineasOcr.Description;
                                    Rec.Quantity := LineasOcr.Quantity;
                                    if Rec.Quantity = 0 Then Rec.Quantity := 1;
                                    If LineasOcr.Amount <> 0 then
                                        Rec."Direct Unit Cost" := LineasOcr.Amount
                                    else
                                        Rec."Direct Unit Cost" := LineasOcr.ImporteNeto;
                                    if Rec."Direct Unit Cost" = 0 then Rec."Direct Unit Cost" := LineasOcr.ImporteTotal;
                                    Rec.Finished := true;
                                    Rec.Insert();
                                end;
                            end;
                        until LineasOcr.Next() = 0;
                end else begin
                    repeat
                        Rec := PurChaseLine;
                        Rec.Finished := true;
                        Rec.Insert();
                    until PurChaseLine.Next() = 0;
                    PurChaseLine.DeleteAll();
                end;

            end;

        end;
        CurrPage.Update(false);
    end;

    procedure InsertaLineas2(Var PurchHeader: Record "Purchase Header"; var Lineas: Record 121; LineNo: Integer)
    var
        Currency: Record Currency;
        PurchLine: Record "Purchase Line";
        Factor: Integer;
        a: Integer;
        b: Integer;
        OrderLines: Record "Purchase Line";
        Calculo: Record "Calculo Albaranes";
        Rec2: Record "Purchase Line";
    begin
        Currency.Initialize(PurchHeader."Currency Code");


        IF PurchHeader."Prices Including VAT" THEN
            Factor := 1
        ELSE
            Factor := 0;
        Rec.Setrange(Description, 'Nº albarán' + Lineas."Document No." + ': - Pedido: ' + Lineas."Order No.");
        If Not Rec.FindFirst() Then begin
            Rec.Init();
            Rec."Line No." := LineNo - 1;
            Rec.Type := Rec.Type::" ";
            Rec.Description := 'Nº albarán' + Lineas."Document No." + ': - Pedido: ' + Lineas."Order No.";
            Rec.Finished := true;
            Rec.INSERT();
        end;
        Rec.Reset();
        Rec.Init();
        Rec2.Init();
        Rec."Line No." := LineNo;
        Rec.Type := Lineas.Type;
        Rec."No." := Lineas."No.";
        Rec2 := Rec;
        Lineas.CALCFIELDS(Facturado);
        if Calculo.Get(Lineas."Document No.") Then Begin Calculo.Calculado := False; Calculo.Modify() End;
        Rec.TRANSFERFIELDS(Lineas);
        Rec."Document Type" := Rec2."Document Type";
        Rec."Document No." := Rec2."Document No.";
        rec."Line No." := Rec2."Line No.";
        Rec."Document No." := Lineas."Order No.";
        Rec."Line No." := Lineas."Order Line No.";
        Rec."Qty. to Invoice" := Rec.Quantity;
        Rec."Qty. Rcd. Not Invoiced" := Rec.Quantity;
        Rec."Quantity Received" := Rec.Quantity;
        Rec."Qty. Rcd. Not Invoiced (Base)" := Rec."Quantity (Base)";
        Rec."Qty. Received (Base)" := Rec."Quantity (Base)";
        Rec."Quantity Invoiced" := 0;
        Rec."Receipt No." := Lineas."Document No.";
        Rec."Receipt Line No." := Lineas."Line No.";
        Rec.Finished := true;

        Rec.INSERT();

    END;

    local procedure CalculaCuentaHistorico(VendorNo: Code[20]; var GLAccountCode: Code[20])
    var
        GLEntry: Record "G/L Entry";
        Vendor: Record Vendor;
    begin
        Clear(GLAccountCode);
        if (VendorNo <> '') and Vendor.Get(VendorNo) then
            if Vendor."Import Def. G/L Acc. No." <> '' then begin
                GLAccountCode := Vendor."Import Def. G/L Acc. No.";
                exit;
            end;

        GLEntry.SetRange("Source No.", VendorNo);
        GLEntry.SetRange("Source Type", GLEntry."Source Type"::Vendor);
        GLEntry.SetRange("Document Type", GLEntry."Document Type"::Invoice);
        GLEntry.SetRange("Gen. Posting Type", GLEntry."Gen. Posting Type"::Purchase);
        if GLEntry.FindLast() then begin

            GLAccountCode := GLEntry."G/L Account No.";
            if Copystr(GLAccountCode, 1, 4) = '4009' then begin
                GLAccountCode := '';
                GLEntry.SetRange("Document Type", GLEntry."Document Type"::Receipt);
                GLEntry.SetRange("Gen. Posting Type");
                GLEntry.SetRange("G/L Account No.", '6', '8');
                if GLEntry.FindLast() then GLAccountCode := GLEntry."G/L Account No.";
            end;


        end;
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

        if not LLM.CallUtilesIAProcess(B64, PurchHeader."Buy-from Vendor No.", HistLines, CompanyInfo, Resp) then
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
                Vendor."Import Net Behavior"::Price:
                    begin
                        Rec."Line Discount %" := 0;
                    end;
                Vendor."Import Net Behavior"::Amount:
                    begin
                        if Rec.Quantity <> 0 then
                            if Rec."Line Discount %" < 100 then
                                Rec."Direct Unit Cost" := (Rec."Direct Unit Cost" / (1 - Rec."Line discount %" / 100)) / Rec.Quantity
                            else
                                Rec."Direct Unit Cost" := Rec."Direct Unit Cost" / Rec.Quantity;
                    end;
                Vendor."Import Net Behavior"::"Price and Discount":
                    begin
                        if Rec."Line Discount %" < 100 then
                            Rec."Direct Unit Cost" := Rec."Direct Unit Cost" / (1 - Rec."Line discount %" / 100);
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
        Rec.Reset();
        Rec.DeleteAll();
        LinesTransferred := true;
        CurrPage.Update(false);
    end;

    // local procedure IsOcrVendorDataBlankorNull(OcrJson: Text): Boolean
    // var
    //     RootObj: JsonObject;
    //     DataToken: JsonToken;
    //     InnerDataToken: JsonToken;
    //     FieldsToken: JsonToken;
    //     FieldsObj: JsonObject;
    // begin
    //     if not RootObj.ReadFrom(OcrJson) then
    //         exit(true);

    //     if not RootObj.Get('data', DataToken) then
    //         exit(true);
    //     if not DataToken.AsObject().Get('data', InnerDataToken) then
    //         exit(true);
    //     if not InnerDataToken.AsObject().Get('fields', FieldsToken) then
    //         exit(true);

    //     FieldsObj := FieldsToken.AsObject();
    //     exit(IsJsonTextBlankNullOrMissing(FieldsObj, 'cifProveedor') or
    //          IsJsonTextBlankNullOrMissing(FieldsObj, 'nombreProveedor'));
    // end;

    local procedure IsJsonTextBlankNullOrMissing(var JsonObj: JsonObject; FieldName: Text): Boolean
    var
        ValueToken: JsonToken;
        ValueTxt: Text;
    begin
        if not JsonObj.Get(FieldName, ValueToken) then
            exit(true);
        if ValueToken.AsValue().IsNull() then
            exit(true);

        ValueTxt := ValueToken.AsValue().AsText();
        exit(DelChr(ValueTxt, '<>', ' ') = '');
    end;

    trigger OnQueryClosePage(CloseAction: Action): Boolean
    begin
        if (not LinesTransferred) and (CloseAction in [Action::OK, Action::LookupOK]) then
            if not Rec.IsEmpty then
                if Confirm('¿Transferir las líneas del buffer al pedido %1 antes de cerrar?', true, PurchHeader."No.") then
                    ApplyLinesToPurchaseOrder();
        exit(true);
    end;
}
