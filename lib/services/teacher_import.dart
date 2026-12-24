const teacherCsvHeader='STI Email,Department';
const teacherBranch='STI College-Malolos';

class TeacherDraft {
  TeacherDraft(this.email,this.department){suggest();}
  String email,department;
  String first='',last='';
  bool firstEdited=false,lastEdited=false;
  String get login=>email.trim().toLowerCase();
  void suggest(){
    final parts=login.split('@').first.split('.');
    String name(String v)=>v.split('-').map((s)=>s.isEmpty?'':s[0].toUpperCase()+s.substring(1)).join('-');
    if(!firstEdited)first=parts.length==2?name(parts.first):'';
    if(!lastEdited)last=parts.length==2?name(parts.last):'';
  }
  bool get validEmail=>login.split('@').first.length<=64 &&
      RegExp(r'^[a-z]+([a-z-]*[a-z])?\.[a-z]+([a-z-]*[a-z])?@malolos\.sti\.edu\.ph$').hasMatch(login);
}

List<TeacherDraft> parseTeachers(String csv){
  if(csv.startsWith('\uFEFF'))csv=csv.substring(1);
  final lines=<List<String>>[];
  var row=<String>[];
  final cell=StringBuffer();
  var quoted=false,closed=false;
  for(var i=0;i<=csv.length;i++){
    final c=i==csv.length?'\n':csv[i];
    if(quoted){
      if(c=='"'){
        if(i+1<csv.length&&csv[i+1]=='"'){cell.write('"');i++;}
        else{quoted=false;closed=true;}
      }else{cell.write(c);}
    }else if(c==','||c=='\n'||c=='\r'){
      row.add(cell.toString().trim());cell.clear();closed=false;
      if(c!=','){
        if(row.any((v)=>v.isNotEmpty)){lines.add(row);}
        row=<String>[];
        if(lines.length>501)throw const FormatException('Import up to 500 teachers at a time.');
      }
    }else if(c=='"'&&cell.isEmpty&&!closed){quoted=true;}
    else if(closed||c=='"'){throw const FormatException('Check CSV quotation marks.');}
    else{cell.write(c);}
  }
  if(quoted||lines.length<2)throw const FormatException('Use the CSV template with at least one teacher.');
  final headers=lines.removeAt(0).map((s)=>s.toLowerCase()).toList();
  if(headers.length!=2||!headers.contains('sti email')||!headers.contains('department')){
    throw const FormatException('Use exactly STI Email and Department as column headers.');
  }
  final result=<TeacherDraft>[];
  for(final r in lines){
    if(r.length!=2)throw FormatException('Check column count on row ${result.length+2}.');
    result.add(TeacherDraft(r[headers.indexOf('sti email')],r[headers.indexOf('department')]));
  }
  return result;
}
