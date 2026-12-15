
function ajax(opt) {
    var xmlhttp;

    if (window.XMLHttpRequest) {
        //  IE7+, Firefox, Chrome, Opera, Safari
        xmlhttp = new XMLHttpRequest();
    } else {
        // IE6, IE5
        xmlhttp = new ActiveXObject('Microsoft.XMLHTTP');
    }

    xmlhttp.upload.addEventListener('progress', function (e) {
        if (opt.progress)
            opt.progress(e)
    })

    xmlhttp.onreadystatechange = function() {
        if (xmlhttp.readyState != 4)
            return;

        // status is 0 on network error, timeout or abort
        if (xmlhttp.status == 200) {
            if (opt.done)
                opt.done(xmlhttp.responseText);
        } else if (opt.fail) {
            opt.fail(xmlhttp.status);
        }
    }

    if (opt.timeout)
        xmlhttp.timeout = opt.timeout;

    var method = 'GET';

    if (opt.data)
        method = 'POST'

    xmlhttp.open(method, opt.url);
    xmlhttp.send(opt.data);
}

function startup(){
    getversion();
    getmtdlayoutlist();
}

function getmtdlayoutlist() {
    ajax({
        url: '/getmtdlayout',
        done: function(mtd_layout_list) {
            if (mtd_layout_list == "error")
                return;

            var cur = document.getElementById('current_mtd_layout');
            var e = document.getElementById('mtd_layout_label');

            // pages such as initramfs.html have no layout selector
            if (!cur || !e)
                return;

            var mtd_layout = mtd_layout_list.split(';');

            cur.innerHTML = "Current mtd layout: " + mtd_layout[0];

            for (var i=1; i<mtd_layout.length; i++) {
                if (mtd_layout[i].length > 0) {
                    e.options.add(new Option(mtd_layout[i], mtd_layout[i]));
                }
            }
            document.getElementById('mtd_layout').style.display = '';
        }
    })
}

function getversion() {
    ajax({
        url: '/version',
        done: function(version) {
            document.getElementById('version').innerHTML = version
        }
    })
}

function upload(name) {
    var file = document.getElementById('file').files[0]
    if (!file)
        return

    document.getElementById('form').style.display = 'none';
    document.getElementById('hint').style.display = 'none';

    var form = new FormData();
    form.append(name, file);

    var mtd_layout_list = document.getElementById('mtd_layout_label');
    if (mtd_layout_list && mtd_layout_list.options.length > 0) {
        var mtd_idx = mtd_layout_list.selectedIndex;
        form.append("mtd_layout", mtd_layout_list.options[mtd_idx].value);
    }

    ajax({
        url: '/upload',
        data: form,
        done: function(resp) {
            if (resp == 'fail') {
                location = '/fail.html';
            } else {
                const info = resp.split(' ');

                document.getElementById('size').style.display = 'block';
                document.getElementById('size').innerHTML = 'Size: ' + info[0];

                document.getElementById('md5').style.display = 'block';
                document.getElementById('md5').innerHTML = 'MD5: ' + info[1];

                if (info[2]) {
                    document.getElementById('mtd').style.display = 'block';
                    document.getElementById('mtd').innerHTML = 'MTD layout: ' + info[2];
                }

                document.getElementById('upgrade').style.display = 'block';
            }
        },
        fail: function(status) {
            location = '/fail.html';
        },
        progress: function(e) {
            var percentage = parseInt(e.loaded / e.total * 100)
            document.getElementById('bar').setAttribute('style', '--percent: ' + percentage);
        }
    })
}
