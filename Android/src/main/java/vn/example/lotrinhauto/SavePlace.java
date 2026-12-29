package vn.example.lotrinhauto;
import android.app.Activity;
import android.os.Bundle;
import android.widget.*;
import android.content.*;
import android.net.Uri;
import java.util.regex.*;
public class SavePlace extends Activity {
    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        LinearLayout panel = new LinearLayout(this);
        panel.setOrientation(LinearLayout.VERTICAL);
        panel.setPadding(48,72,48,40);
        TextView title = new TextView(this);
        title.setText("Lộ Trình  /  Android Auto"); title.setTextSize(24);
        panel.addView(title);
        EditText name = new EditText(this), point = new EditText(this);
        name.setHint("Tên điểm đến"); point.setHint("Vĩ độ, kinh độ hoặc liên kết Apple Maps");
        if(Intent.ACTION_SEND.equals(getIntent().getAction())) point.setText(getIntent().getStringExtra(Intent.EXTRA_TEXT));
        panel.addView(name); panel.addView(point);
        Button save = new Button(this); save.setText("Lưu cho Android Auto"); panel.addView(save);
        TextView status = new TextView(this); panel.addView(status);
        SharedPreferences data = getSharedPreferences("places",MODE_PRIVATE);
        Runnable show = () -> {
            StringBuilder list = new StringBuilder("5 điểm đến gần nhất\n\n");
            for(int i=0;i<5;i++) if(data.contains("p"+i)) list.append(data.getString("n"+i,"")).append("\n").append(data.getString("p"+i,"")).append("\n\n");
            status.setText(list);
        };
        show.run();
        save.setOnClickListener(v -> {
            Matcher m=Pattern.compile("(?<![\\d.])(-?\\d{1,3}(?:\\.\\d+)?)\\s*,\\s*(-?\\d{1,3}(?:\\.\\d+)?)(?![\\d.])").matcher(Uri.decode(point.getText().toString()));
            if(!m.find() || Math.abs(Double.parseDouble(m.group(1)))>90 || Math.abs(Double.parseDouble(m.group(2)))>180) { point.setError("Kiểm tra tọa độ"); return; }
            String xy=m.group(1)+","+m.group(2), label=name.getText().toString().trim();
            SharedPreferences.Editor edit=data.edit().clear();
            edit.putString("p0",xy).putString("n0",label.isEmpty()?xy:label);
            int j=1;
            for(int i=0;i<5 && j<5;i++) if(data.contains("p"+i) && !xy.equals(data.getString("p"+i,""))) {
                edit.putString("p"+j,data.getString("p"+i,"")).putString("n"+j,data.getString("n"+i,"")); j++;
            }
            edit.apply(); show.run(); point.setText(""); name.setText("");
        });
        Button clear=new Button(this); clear.setText("Xóa danh sách");
        clear.setOnClickListener(v -> new android.app.AlertDialog.Builder(this).setMessage("Xóa các điểm đã lưu?").setPositiveButton("Xóa",(d,i)->{data.edit().clear().apply();show.run();}).setNegativeButton("Hủy",null).show());
        panel.addView(clear); ScrollView scroll=new ScrollView(this); scroll.addView(panel);setContentView(scroll);
    }
}
