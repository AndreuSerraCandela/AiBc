// table 50101 "Purchase Line Import Buffer"
// {
//     Caption = 'Buffer importación líneas compra';
//     TableType = Temporary;

//     fields
//     {
//         field(1; "Line No."; Integer)
//         {
//             Caption = 'Nº línea';
//         }
//         field(10; Type; Enum "Purchase Line Type")
//         {
//             Caption = 'Tipo';
//         }
//         field(20; "No."; Code[20])
//         {
//             Caption = 'Nº';
//         }
//         field(30; Description; Text[100])
//         {
//             Caption = 'Descripción';
//         }
//         field(40; Quantity; Decimal)
//         {
//             Caption = 'Cantidad';
//             DecimalPlaces = 0 : 5;
//         }
//         field(50; "Direct Unit Cost"; Decimal)
//         {
//             Caption = 'Costo unitario directo';
//             AutoFormatType = 2;
//         }
//         field(60; "Vendor Item No."; Text[50])
//         {
//             Caption = 'Cód. producto proveedor';
//         }
//     }

//     keys
//     {
//         key(PK; "Line No.")
//         {
//             Clustered = true;
//         }
//     }
// }
